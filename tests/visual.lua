-- Run from the package directory with Lua 5.3. No Q-SYS services or test dependencies needed.
local function read(path)
    local f = assert(io.open(path,"rb"))
    local s = f:read("*a")
    f:close()
    return s
end
local source = read("Flow Nodes.qplug")
local function environment(extra) return setmetatable(extra or {}, {__index=_G}) end
local design = environment()
local compile, catalog, categories = assert(load(source .. "\nreturn compileVisual,catalog,categories","editor","t",design))()
local graph, roots = dofile("src/room-status.lua")
local generated, nodes, count, live = compile(graph,roots,"Room Status",1)
assert(nodes == 5 and count == 2 and generated == read("Room Status.qplug"))

local function stage(code, env)
    assert(load(code,"generated","t",env))()
    return env
end
local function definitions(plugin)
    local c = {}
    for _, item in ipairs(plugin.GetControls({})) do
        assert(not c[item.Name])
        c[item.Name] = {String=type(item.DefaultValue)=="string" and item.DefaultValue or "",
            Boolean=false,Value=type(item.DefaultValue)=="number" and item.DefaultValue or 0,definition=item}
    end
    return c
end
local exported = stage(generated,environment())
local credit="Developed by Aron Scolaro - aronscolaro.com  |  GPLv3"
assert(design.PluginInfo.Author==credit and exported.PluginInfo.Author==credit)
assert(type(exported.GetProperties) == "function" and next(exported.GetProperties()) == nil)
assert(generated:find("SPDX-License-Identifier: GPL-3.0-only",1,true))
local C = definitions(exported)
local layout, decoration = exported.GetControlLayout({})
local function credited(graphics)
    for _,item in ipairs(graphics) do if item.Type=="Label" and item.Text==credit then return true end end
    return false
end
assert(credited(decoration))
assert(C.StartMeeting.definition.ButtonType == "Trigger" and layout.StartMeeting.Legend == "Start meeting")
assert(C.RoomStatus.definition.IndicatorType == "Text" and layout.RoomStatus.IsReadOnly)
assert(layout.StartMeeting.Position[1] < layout.RoomStatus.Position[1])
stage(generated,environment({Controls=C}))
C.StartMeeting.EventHandler(C.StartMeeting)
assert(C.RoomStatus.String == "Meeting in progress")
local panel = compile(graph,roots,"Room Status",1,true)
local debugPanel = stage(panel,environment())
assert(type(debugPanel.GetProperties) == "function" and next(debugPanel.GetProperties()) == nil)
local cp = definitions(debugPanel)
assert(debugPanel.PluginInfo.Id ~= exported.PluginInfo.Id and cp.code.definition.PinStyle == "Input")
assert(debugPanel.PluginInfo.Author==credit and credited(select(2,debugPanel.GetControlLayout({}))))
assert(debugPanel.GetControlLayout({}).code.Style=="None")
stage(panel,environment({Controls=cp}))
assert(not cp.StartMeeting.EventHandler)
stage(live,environment({Controls=cp}))
cp.StartMeeting.EventHandler(cp.StartMeeting)
assert(cp.RoomStatus.String=="Meeting in progress")

-- Exercise Lua semantics through nodes. Values are wired to the same compiler used by the builder.
local g, nextId = {}, 0
local function n(op, config, ...)
    nextId = nextId+1
    local id, inputs = tostring(nextId), {}
    for i,v in pairs({...}) do inputs["In"..i] = tostring(v) end
    g[id]={op=op,fields=config or {},inputs=inputs}
    return id
end
local function name(s) return n("Name",{Identifier=s}) end
local function text(s) return n("Text",{Text=s}) end
local function number(s) return n("Number",{["Number literal"]=tostring(s)}) end
local function bin(a,op,b) return n("Binary operation",{["Binary operator"]=op},a,b) end
local function un(op,a) return n("Unary operation",{["Unary operator"]=op},a) end
local function chain(op,...)
    local a={...}
    local head=a[1]
    for i=2,#a do head=n(op,nil,head,a[i]) end
    return head
end
local function list(...) return chain("List",...) end
local function seq(...) return chain("Sequence",...) end
local function call(path,args) return n("Call API",{["API name"]=path},args) end
local function assign(to,val) return n("Assign",nil,to,val) end
local function locals(ids,v) return n("Local variables",{Identifiers=ids},v) end
local function ret(v) return n("Return",nil,v) end
local function member(obj,field) return n("Member",{["Member name"]=field},obj) end
local function key(k,v) return n("Keyed entry",nil,k,v) end
local function record(entries) return n("Table",nil,entries) end
local function varargs() return n("Varargs") end
local function localfn(id,params,body) return n("Local function",{["Function name"]=id,Parameters=params},body) end
local function fn(params,body) return n("Function value",{Parameters=params},body) end
local function define(id,params,body) return n("Define function",{["Function name"]=id,Parameters=params},body) end
local function run(root, extra, otherRoots)
    local rt = environment(extra or {})
    rt.Controls = rt.Controls or {}
    local r = otherRoots or {}
    r.Program = root
    local code = compile(g,r,"Language Test",7)
    return stage(code,rt), code
end
local one, seven, ten = number(1),number(7),number(10)
local captured = localfn("factory","x",ret(fn("y",ret(bin(name("x"),"+",name("y"))))))
local fnmulti = localfn("multi","x, ...",ret(list(name("x"),varargs())))
local rest = localfn("rest","...",ret(record(varargs())))
local pack = call("multi",list(one,seven,ten))
local constructor = record(chain("Table entries",key(text("key"),seven),one,pack))
local fac = localfn("factorial","x",n("If",nil,bin(name("x"),"<=",one),ret(one),
    ret(bin(name("x"),"*",call("factorial",bin(name("x"),"-",one))))))
local program=seq(captured,fnmulti,rest,fac,locals("add",call("factory",seven)),
    assign(name("closureResult"),n("Call function",nil,name("add"),ten)),
    locals("a, b, c",pack),assign(list(name("a"),name("b")),list(name("b"),name("a"))),
    assign(name("swapped"),record(chain("Table entries",name("a"),name("b"),name("c")))),
    assign(name("single"),record(n("Single result",nil,pack))),
    assign(name("numbers"),constructor),assign(name("factorialResult"),call("factorial",number(5))),
    assign(name("packed"),call("rest",list(one,seven,ten))))
local e = run(program)
assert(e.closureResult==17 and e.factorialResult==120 and #e.single==1 and #e.packed==3)
assert(e.swapped[1]==7 and e.swapped[2]==1 and e.swapped[3]==10 and e.numbers.key==7 and #e.numbers==4)

local obj = name("obj")
local makeObject = locals("obj",record(key(text("value"),ten)))
local addMethod = define("obj:add","v",assign(member(name("self"),"value"),bin(member(name("self"),"value"),"+",name("v"))))
local tableSet = assign(n("Index",nil,obj,text("binary")),n("Bytes",{["Bytes in hex"]="00 0d 0A FF"}))
local loopCount = assign(name("sum"),bin(name("sum"),"+",name("i")))
local range = n("For range",{Identifier="i"},one,seven,number(2),loopCount)
local whileLoop = n("While",nil,n("Boolean"),seq(assign(name("sum"),bin(name("sum"),"+",one)),n("Break")))
local repeatLoop = n("Repeat until",nil,seq(locals("t",name("sum")),assign(name("sum"),bin(name("sum"),"-",one))),bin(name("t"),"<=",ten))
local each = n("For each",{Identifiers="i, v"},call("ipairs",record(chain("Table entries",one,seven,ten))),
    assign(name("sum"),bin(name("sum"),"+",name("v"))))
local label, jump = n("Label",{["Label name"]="done"}), n("Go to",{["Label name"]="done"})
local nilNode=n("Nil")
local value="row\n    \"x\"\\\0\t\r\nwith Unicode · ç"
program=seq(makeObject,addMethod,n("Call method",{["Method name"]="add"},obj,seven),tableSet,
    assign(name("outObj"),obj),assign(name("sum"),number(0)),range,whileLoop,repeatLoop,each,
    n("Scope",nil,locals("sum",number(100))),jump,assign(name("sum"),number(-1)),label,
    assign(name("stringValue"),text(value)),assign(name("falseValue"),bin(n("Boolean",{["Boolean value"]="False"}),"and",call("mustNotRun"))),
    assign(name("fallback"),bin(nilNode,"or",ten)),assign(name("bit"),bin(un("~",number(0)),"&",number("0x0f"))))
e=run(program)
assert(e.outObj.value==17 and e.outObj.binary=="\0\r\n\xff" and e.sum==27 and e.bit==15)
assert(e.stringValue==value and e.falseValue==false and e.fallback==10)
local forTwo = n("For range",{Identifier="i"},one,number(2),nil,assign(name("steps"),name("i")))
assert(run(forTwo).steps==2)
local allOps={["+"]=10,["-"]=4,["*"]=21,["/"]=7/3,["//"]=2,["%"]=1,["^"]=343,[".."]="73",
    ["=="]=false,["~="]=true,["<"]=false,["<="]=false,[">"]=true,[">="]=true,["and"]=3,["or"]=7,
    ["&"]=3,["|"]=7,["~"]=4,["<<"]=56,[">>"]=0}
for op,result in pairs(allOps) do assert(run(assign(name("answer"),bin(seven,op,number(3)))).answer==result,op) end
for op,operand in pairs({["#"]=text("abc"),["not"]=nilNode,["-"]=seven,["~"]=number(0)}) do
    assert(run(assign(name("answer"),un(op,operand))).answer==({["#"]=3,["not"]=true,["-"]=-7,["~"]=-1})[op])
end

-- Real callback shapes with mock Q-SYS endpoints and a first-class handler passed to an API.
local button=n("UCI control",{["Control ID"]="Mute",Widget="Toggle button"})
local led=n("UCI control",{["Control ID"]="Light",Widget="LED"})
local readCheck=n("Read control",{["Control field"]="Boolean"},button)
local setCheck=n("Set control",{["Control field"]="Boolean"},led,readCheck)
local timerSeconds, scheduled, getOptions
local changed=n("When control changes",nil,button,n("After delay",nil,number("0.25"),setCheck))
local httpArgs=record(chain("Table entries",key(text("Url"),text("https://example.invalid/status")),
    key(text("EventHandler"),fn("request, status",assign(name("statusCode"),name("status"))))))
local native=n("Named component",{["Component name"]="Mixer"})
local mock=environment({Controls={Mute={Boolean=true},Light={}},Component={New=function(s) assert(s=="Mixer"); return {gain=9} end},
    Timer={CallAfter=function(cb,t) scheduled,timerSeconds=cb,t end}, HttpClient={Get=function(opts) getOptions=opts end}})
e=run(seq(changed,call("HttpClient.Get",httpArgs),assign(name("gain"),member(native,"gain"))),mock)
e.Controls.Mute.EventHandler(e.Controls.Mute)
assert(timerSeconds==0.25 and not mock.Controls.Light.Boolean)
scheduled()
getOptions.EventHandler(nil,204)
assert(mock.Controls.Light.Boolean and e.statusCode==204 and e.gain==9)

-- Shared locals are visible to both stages. Designer-only hooks run without runtime services.
local shared=locals("accent",text("Desk"))
local designHook=define("GetPrettyName","props",ret(name("accent")))
local rt, staged = run(assign(name("installed"),name("accent")),nil,{Shared=shared,Designer=designHook})
local ds=stage(staged,environment())
assert(ds.GetPrettyName({})=="Desk" and not ds.installed and rt.installed=="Desk")
local designPanel=compile(g,{Shared=shared,Designer=designHook,Program=assign(name("installed"),name("accent"))},"Stage Test",3,true)
assert(stage(designPanel,environment()).GetPrettyName({})=="Desk")
local widgets={}
for i,style in ipairs({"Trigger button","Toggle button","Momentary button","Fader","Integer knob","Text input","Text display","LED","Combo box","List box"}) do
    widgets[i]=n("UCI control",{["Control ID"]="w"..i,Widget=style,["Panel order"]=i,["Pin direction"]=i==1 and "None" or "Automatic"})
end
local wSource,_,wn=compile(g,{Interface=list(table.unpack(widgets))},"All Controls",1)
local wPanel=stage(wSource,environment())
local defs=definitions(wPanel)
assert(wn==10 and not defs.w1.definition.UserPin and defs.w4.definition.ControlUnit=="Float")
assert(defs.w5.definition.ControlUnit=="Integer" and defs.w6.definition.ControlType=="Text")
assert(defs.w7.definition.PinStyle=="Output" and wPanel.GetControlLayout({}).w8.Style=="Led")

assert(defs.w9.definition.ControlType=="Text" and wPanel.GetControlLayout({}).w10.Style=="ListBox")
local apiPreset = n("Call API",{["API preset"]="string.format",["API name"]="ignored"},list(text("%04d"),seven))
assert(run(assign(name("formatted"),apiPreset)).formatted=="0007")
local results = {}
for i=1,32 do results[i]=assign(name("v"),number(i)) end
local checkpoints = 0
local checked = compile(g,{Program=seq(table.unpack(results))},"Long graph",1,false,function() checkpoints=checkpoints+1 end)
assert(checkpoints>0 and stage(checked,environment({Controls={}})).v==32)

local function invalid(op,expected,want)
    local ok,err=pcall(compile,g,{[want or "Program"]=op},"Test",1)
    assert(not ok and tostring(err):find(expected,1,true), tostring(err))
end
invalid(n("Set control"),"needs a wire")
invalid(number(3),"expects statement")
invalid(n("Break"),"enclosing loop")
invalid(n("While",nil,n("Boolean"),localfn("cb","",n("Break"))),"enclosing loop")
invalid(localfn("cb","",ret(varargs())),"Varargs needs")
invalid(localfn("x","..., v",nil),"last parameter")
invalid(assign(name("end"),number(1)),"identifier")
invalid(assign(one,number(2)),"expects targets")
invalid(call("Timer.New()"),"identifier")
invalid(assign(name("v"),n("Bytes",{["Bytes in hex"]="04f"})),"hexadecimal pairs")
invalid(assign(name("v"),n("Number",{["Number literal"]="3+4"})),"numeric literal")
invalid(n("Go to",{["Label name"]="missing"}),"Lua syntax")
invalid(list(button,n("UCI control",{["Control ID"]="Mute"})),"Two UCI","Interface")
invalid(n("UCI control",{["Control ID"]="range",Widget="Integer knob",Maximum=1000000000}),"Q-SYS control limits","Interface")
local duplicated = one
for i=1,23 do duplicated=bin(duplicated,"+",duplicated) end
invalid(assign(name("tooLarge"),duplicated),"repeats over 1 MiB")
local cycle=n("Scope")
g[cycle].inputs.In1=cycle
invalid(cycle,"Wire cycle")
invalid(n("Scope",nil,"missing"),"no responding node")
assert(not pcall(compile,g,{},"Empty",1))
assert(not pcall(compile,g,{Interface=button},"Bad~Title",1))

-- Every native operation is selectable, exposes the pins used by the compiler and hides other inspectors.
local opCount=0
local function props(groupName,op)
    local p={}
    for _, item in ipairs(design.GetProperties()) do p[item.Name]=item end
    if groupName then
        p.Category.Value=groupName
        p[groupName .. " node"].Value=op
    end
    return p
end
for op,d in pairs(catalog) do
    opCount=opCount+1
    local p=props(d.group,op)
    design.RectifyProperties(p)
    assert(not p[d.group .. " node"].IsHidden and p["TCP Host"].IsHidden)
    for _,groupName in ipairs(categories) do assert(p[groupName.." node"].IsHidden==(d.group~=groupName)) end
    local cs=design.GetControls(p)
    local visible,graphics=design.GetControlLayout(p)
    assert(#cs==#d.ports+1 and credited(graphics) and design.GetPrettyName(p)~="")
    for i,pt in ipairs(d.ports) do assert(cs[i].Name=="In"..i and visible[cs[i].Name].PrettyName==pt[1]) end
end
print(("PASS: %d operations, standalone UCI, preview adapter, Lua expressions, control flow, functions, Q-SYS callbacks, design hooks and diagnostics"):format(opCount))
