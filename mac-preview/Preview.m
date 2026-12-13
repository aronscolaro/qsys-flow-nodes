#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>
#include <lua.h>
#include <lauxlib.h>
#include <lualib.h>
#include <math.h>

typedef void (^Reply)(id, NSString *);

static NSString *luaString(lua_State *L, int i) {
    size_t length;
    const char *s=lua_tolstring(L,i,&length);
    if (!s) return @"";
    return [[NSString alloc] initWithBytes:s length:length encoding:NSUTF8StringEncoding]
        ?: [NSString stringWithFormat:@"<%lu binary bytes>",(unsigned long)length];
}
static id unpackLua(lua_State *L,int index) {
    int i=lua_absindex(L,index);
    switch (lua_type(L,i)) {
        case LUA_TSTRING: return luaString(L,i);
        case LUA_TNUMBER: { double v=lua_tonumber(L,i); return isfinite(v)?@(v):[NSNull null]; }
        case LUA_TBOOLEAN: return @(lua_toboolean(L,i)!=0);
        case LUA_TTABLE: {
            size_t count=lua_rawlen(L,i);
            if (count) {
                NSMutableArray *items=[NSMutableArray arrayWithCapacity:count];
                for (size_t n=1;n<=count;n++) {
                    lua_rawgeti(L,i,(lua_Integer)n); [items addObject:unpackLua(L,-1)]; lua_pop(L,1);
                }
                return items;
            }
            NSMutableDictionary *map=[NSMutableDictionary dictionary];
            lua_pushnil(L);
            while (lua_next(L,i)) {
                if (lua_type(L,-2)==LUA_TSTRING) map[luaString(L,-2)]=unpackLua(L,-1);
                lua_pop(L,1);
            }
            return map.count?map:@[];
        }
        default: return NSNull.null;
    }
}
static void pushLua(lua_State *L,id obj) {
    if ([obj isKindOfClass:NSString.class]) {
        NSData *bytes=[obj dataUsingEncoding:NSUTF8StringEncoding]; lua_pushlstring(L,bytes.bytes,bytes.length);
    } else if ([obj isKindOfClass:NSNumber.class]) {
        if (CFGetTypeID((__bridge CFTypeRef)obj)==CFBooleanGetTypeID()) lua_pushboolean(L,[obj boolValue]);
        else if (CFNumberIsFloatType((__bridge CFNumberRef)obj)) lua_pushnumber(L,[obj doubleValue]);
        else lua_pushinteger(L,[obj longLongValue]);
    } else if ([obj isKindOfClass:NSArray.class]) {
        lua_createtable(L,(int)[obj count],0);
        int i=0;
        for (id value in obj) { pushLua(L,value); lua_rawseti(L,-2,++i); }
    } else if ([obj isKindOfClass:NSDictionary.class]) {
        lua_createtable(L,0,(int)[obj count]);
        for (NSString *key in obj) { pushLua(L,obj[key]); lua_setfield(L,-2,key.UTF8String); }
    } else lua_pushnil(L);
}
static int now(lua_State *L) { lua_pushnumber(L,NSProcessInfo.processInfo.systemUptime); return 1; }

@interface Runtime : NSObject
@property(nonatomic,readonly) id metadata;
- (id)call:(NSString *)fn argument:(id)arg;
@end
@implementation Runtime {
    lua_State *_L;
}
- (void)check:(int)status {
    if (status==LUA_OK) return;
    NSString *reason=luaString(_L,-1);
    lua_settop(_L,0);
    @throw [NSException exceptionWithName:@"Lua" reason:reason userInfo:nil];
}
- (instancetype)init {
    self=[super init];
    if (self) {
        _L=luaL_newstate();
        if (!_L) @throw [NSException exceptionWithName:@"Lua" reason:@"Could not start Lua." userInfo:nil];
        luaL_openlibs(_L);
        lua_pushcfunction(_L,now); lua_setglobal(_L,"previewClock");
        for (NSString *file in @[@"host",@"studio"]) {
            NSString *path=[NSBundle.mainBundle pathForResource:file ofType:@"lua"];
            if (!path) @throw [NSException exceptionWithName:@"Resources" reason:[file stringByAppendingString:@".lua is missing."] userInfo:nil];
            [self check:luaL_dofile(_L,path.fileSystemRepresentation)];
        }
        _metadata=[self call:@"loadStudio" argument:NSBundle.mainBundle.resourcePath];
    }
    return self;
}
- (id)call:(NSString *)fn argument:(id)arg {
    lua_getglobal(_L,fn.UTF8String);
    if (arg) pushLua(_L,arg);
    [self check:lua_pcall(_L,arg?1:0,1,0)];
    id result=unpackLua(_L,-1); lua_pop(_L,1);
    return result;
}
- (void)dealloc { if (_L) lua_close(_L); }
@end

@interface Studio : NSObject <NSApplicationDelegate,WKScriptMessageHandlerWithReply,WKNavigationDelegate,NSWindowDelegate>
@property(nonatomic,strong) NSWindow *window;
@property(nonatomic,strong) WKWebView *web;
@property(nonatomic,strong) Runtime *lua;
@property(nonatomic,strong) NSURL *draftURL;
@property(nonatomic,strong) NSURL *captureURL;
@property(nonatomic) BOOL isolated;
@end

@implementation Studio
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app { return YES; }
- (void)applicationWillTerminate:(NSNotification *)note {
    if (self.isolated && self.draftURL) [NSFileManager.defaultManager removeItemAtURL:self.draftURL error:NULL];
}
- (void)menuAction:(NSMenuItem *)item {
    [self.web callAsyncJavaScript:@"window.dispatchEvent(new CustomEvent('studio-command',{detail:command}));"
        arguments:@{@"command":item.representedObject} inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:nil];
}
- (void)menus {
    NSMenu *bar=[NSMenu new]; NSApp.mainMenu=bar;
    for (NSString *name in @[@"Flow Nodes",@"File",@"Edit"]) {
        NSMenuItem *parent=[NSMenuItem new]; [bar addItem:parent];
        NSMenu *menu=[[NSMenu alloc] initWithTitle:name]; parent.submenu=menu;
        if ([name isEqual:@"Flow Nodes"]) [menu addItemWithTitle:@"Quit Flow Nodes" action:@selector(terminate:) keyEquivalent:@"q"];
        else if ([name isEqual:@"File"]) {
            for (NSArray *entry in @[@[@"New Automation",@"new",@"n"],@[@"Open…",@"open",@"o"],@[@"Save…",@"save",@"s"],@[@"Export Q-SYS Plugin…",@"export",@""],@[@"Run Automation",@"run",@"r"]]) {
                NSMenuItem *item=[menu addItemWithTitle:entry[0] action:@selector(menuAction:) keyEquivalent:entry[2]];
                item.target=self; item.representedObject=entry[1];
            }
        } else {
            for (NSArray *entry in @[@[@"Undo",@"undo",@"z"],@[@"Redo",@"redo",@"Z"]]) {
                NSMenuItem *item=[menu addItemWithTitle:entry[0] action:@selector(menuAction:) keyEquivalent:entry[2]];
                item.target=self; item.representedObject=entry[1];
            }
            [menu addItem:NSMenuItem.separatorItem];
            for (NSArray *entry in @[@[@"Cut",@"cut:",@"x"],@[@"Copy",@"copy:",@"c"],@[@"Paste",@"paste:",@"v"],@[@"Select All",@"selectAll:",@"a"]])
                [menu addItemWithTitle:entry[0] action:NSSelectorFromString(entry[1]) keyEquivalent:entry[2]];
        }
    }
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    @try {
        NSArray *args=NSProcessInfo.processInfo.arguments;
        self.isolated=[args containsObject:@"--isolated"];
        NSUInteger at=[args indexOfObject:@"--capture"];
        if (at!=NSNotFound && at+1<args.count) { self.captureURL=[NSURL fileURLWithPath:args[at+1]]; self.isolated=YES; }
        NSURL *support=[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
        self.draftURL=[[support URLByAppendingPathComponent:@"Flow Nodes"] URLByAppendingPathComponent:@"Current.flownodes"];
        if (self.isolated) {
            NSURL *temporary=[NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:@"FlowNodes-WindowChecks"];
            self.draftURL=[temporary URLByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"json"]];
        }
        self.lua=[Runtime new];
        WKWebViewConfiguration *config=[WKWebViewConfiguration new];
        [config.userContentController addScriptMessageHandlerWithReply:self contentWorld:WKContentWorld.pageWorld name:@"studio"];
        self.web=[[WKWebView alloc] initWithFrame:NSZeroRect configuration:config];
        self.web.navigationDelegate=self;
        self.window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,1300,800)
            styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable|NSWindowStyleMaskResizable
            backing:NSBackingStoreBuffered defer:NO];
        self.window.contentMinSize=NSMakeSize(860,550);
        self.window.title=@"Flow Nodes · Automation Editor"; self.window.delegate=self;
        self.window.appearance=[NSAppearance appearanceNamed:NSAppearanceNameAqua];
        self.window.contentView=self.web; [self menus];
        NSURL *page=[NSBundle.mainBundle URLForResource:@"editor" withExtension:@"html"];
        [self.web loadFileURL:page allowingReadAccessToURL:NSBundle.mainBundle.resourceURL];
        [self.window center];
        if (self.isolated) [self.window orderBack:nil];
        else { [self.window makeKeyAndOrderFront:nil]; [NSApp activateIgnoringOtherApps:YES]; }
    } @catch (NSException *e) {
        NSAlert *alert=[NSAlert new]; alert.messageText=@"Flow Nodes could not open"; alert.informativeText=e.reason; [alert runModal]; [NSApp terminate:nil];
    }
}
- (void)webView:(WKWebView *)web decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
    NSURL *page=[NSBundle.mainBundle URLForResource:@"editor" withExtension:@"html"];
    decide([action.request.URL.path isEqual:page.path] && action.request.URL.isFileURL ? WKNavigationActionPolicyAllow:WKNavigationActionPolicyCancel);
}
- (void)writeDocument:(NSData *)data name:(NSString *)name extension:(NSString *)ext reply:(Reply)reply {
    NSSavePanel *panel=[NSSavePanel savePanel];
    panel.nameFieldStringValue=[[(name.length?name:@"Automation") stringByReplacingOccurrencesOfString:@"/" withString:@"-"] stringByAppendingPathExtension:ext];
    panel.canCreateDirectories=YES;
    panel.title=[ext isEqual:@"qplug"]?@"Export Q-SYS Plugin":@"Save Automation";
    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse response) {
        if (response!=NSModalResponseOK) { reply(@NO,nil); return; }
        NSError *error=nil;
        NSURL *target=panel.URL;
        if (target.pathExtension.length==0) target=[target URLByAppendingPathExtension:ext];
        if ([data writeToURL:target options:NSDataWritingAtomic error:&error]) reply(target.lastPathComponent,nil);
        else reply(nil,error.localizedDescription);
    }];
}
- (void)openDocument:(Reply)reply {
    NSOpenPanel *panel=[NSOpenPanel openPanel]; panel.title=@"Open Flow Nodes Automation";
    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse response) {
        if (response!=NSModalResponseOK) { reply(@NO,nil); return; }
        NSError *error=nil;
        NSData *data=[NSData dataWithContentsOfURL:panel.URL options:0 error:&error];
        id doc=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:&error]:nil;
        if (!doc) { reply(nil,error.localizedDescription); return; }
        @try { [self checkDocument:doc]; reply(doc,nil); }
        @catch (NSException *e) { reply(nil,e.reason); }
    }];
}
- (void)checkDocument:(id)document {
    if (![document isKindOfClass:NSDictionary.class] || ![document[@"nodes"] isKindOfClass:NSArray.class])
        @throw [NSException exceptionWithName:@"Document" reason:@"Choose a Flow Nodes automation with an ordered list of nodes." userInfo:nil];
    [self.lua call:@"checkDocument" argument:document];
}
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message replyHandler:(Reply)reply {
    if (!message.frameInfo.isMainFrame || ![message.body isKindOfClass:NSDictionary.class]) { reply(nil,@"Invalid editor request."); return; }
    NSString *op=message.body[@"op"]; id data=message.body[@"data"];
    @try {
        if ([op isEqual:@"boot"]) {
            NSData *saved=self.isolated?nil:[NSData dataWithContentsOfURL:self.draftURL];
            id draft=saved?[NSJSONSerialization JSONObjectWithData:saved options:0 error:NULL]:nil;
            NSString *notice=saved && !draft?@"The saved draft could not be read. Open a saved automation to recover it.":nil;
            if (draft) {
                @try { [self checkDocument:draft[@"document"]]; }
                @catch (NSException *e) { draft=nil; notice=e.reason; }
            }
            reply(@{@"meta":self.lua.metadata,@"draft":draft?:NSNull.null,@"notice":notice?:@"",@"capture":@(self.captureURL!=nil)},nil);
        } else if ([op isEqual:@"draft"]) {
            {
                NSError *error=nil;
                NSData *json=[NSJSONSerialization dataWithJSONObject:data options:0 error:&error];
                if (!json || ![NSFileManager.defaultManager createDirectoryAtURL:self.draftURL.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:&error] ||
                    ![json writeToURL:self.draftURL options:NSDataWritingAtomic error:&error]) { reply(nil,error.localizedDescription); return; }
            }
            reply(@YES,nil);
        } else if ([op isEqual:@"open"]) [self openDocument:reply];
        else if ([op isEqual:@"save"]) {
            [self checkDocument:data];
            NSError *error=nil;
            NSData *json=[NSJSONSerialization dataWithJSONObject:data options:NSJSONWritingPrettyPrinted|NSJSONWritingSortedKeys error:&error];
            if (!json) reply(nil,error.localizedDescription);
            else [self writeDocument:json name:data[@"name"] extension:@"flownodes" reply:reply];
        } else if ([op isEqual:@"export"]) {
            NSDictionary *build=[self.lua call:@"buildDocument" argument:data];
            [self writeDocument:[build[@"source"] dataUsingEncoding:NSUTF8StringEncoding] name:data[@"name"] extension:@"qplug" reply:reply];
        } else if ([op isEqual:@"diagnose"] || [op isEqual:@"run"] || [op isEqual:@"input"] || [op isEqual:@"tick"] || [op isEqual:@"stop"]) {
            NSDictionary *methods=@{@"diagnose":@"diagnoseDocument",@"run":@"runDocument",@"input":@"simulateInput",@"tick":@"tickSimulation",@"stop":@"stopSimulation"};
            reply([self.lua call:methods[op] argument:data],nil);
        } else if ([op isEqual:@"capture"] && self.captureURL) {
            [self.web takeSnapshotWithConfiguration:nil completionHandler:^(NSImage *image,NSError *error) {
                if (!image) {reply(nil,error.localizedDescription);return;}
                NSData *png=[[NSBitmapImageRep imageRepWithData:image.TIFFRepresentation] representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
                NSError *writeError=nil;
                BOOL ok=[png writeToURL:self.captureURL options:NSDataWritingAtomic error:&writeError];
                reply(ok?@YES:nil,writeError.localizedDescription);
            }];
        } else reply(nil,@"Unknown editor action.");
    } @catch (NSException *e) { reply(nil,e.reason?:@"The operation could not be completed."); }
}
@end

int main(void) {
    @autoreleasepool {
        NSApplication *app=NSApplication.sharedApplication; [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        __attribute__((objc_precise_lifetime)) Studio *studio=[Studio new];
        app.delegate=studio; [app run];
    }
    return 0;
}
