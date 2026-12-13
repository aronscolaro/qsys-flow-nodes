-- Emulate native text-pin transport, deferred notifications, build controls and file export.
local function read(path)
    local f=assert(io.open(path,"rb"))
    local bytes=f:read("*a")
    f:close()
    return bytes
end
local editor=read("Flow Nodes.qplug")
local handlers,queue,files,requests={},{},{},{}
local now,inSubscribe=0,false
local dropNext,delayAnswer=false,0
local function defer(fn,delay) queue[#queue+1]={at=now+delay,fn=fn} end
local function advance(delta)
    local stop=now+delta
    while true do
        local nextIndex
        for i,task in ipairs(queue) do
            if task.at<=stop and (not nextIndex or task.at<queue[nextIndex].at) then nextIndex=i end
        end
        if not nextIndex then break end
        local task=table.remove(queue,nextIndex)
        now=task.at
        task.fn()
    end
    now=stop
end
local Notifications={}
function Notifications.Subscribe(topic,handler)
    assert(not handlers[topic],"duplicate native instance identity")
    handlers[topic]=handler
    return topic
end
function Notifications.Publish(topic,data)
    assert(not inSubscribe,"nested publish is prohibited by Q-SYS")
    if data.builder then requests[topic]=(requests[topic] or 0)+1 end
    if dropNext and data.builder then dropNext=false;return end
    local function deliver()
        inSubscribe=true
        if handlers[topic] then handlers[topic](topic,data) end
        inSubscribe=false
    end
    if data.node and delayAnswer>0 then defer(deliver,delayAnswer) else deliver() end
end
local fileAccess=true
local fs={open=function(path,mode)
    assert(path:match("^media/Flow Nodes/[^/]+%.qplug$"))
    if not fileAccess then return nil,"unavailable" end
    if mode=="rb" then return files[path] and {close=function() return true end} end
    return {write=function(_,v) files[path]=v;return true end,close=function() return true end}
end}
local function new(overrides)
    local env=setmetatable({Timer={Now=function() return now end,CallAfter=defer},Notifications=Notifications,
        dir={get=function() return {} end},io=fs},{__index=_G})
    local chunk=assert(load(editor,"Flow Nodes","t",env))
    chunk()
    local p,c={},{}
    for _,prop in ipairs(env.GetProperties()) do p[prop.Name]=prop end
    for key,value in pairs(overrides) do assert(p[key],key).Value=value end
    env.RectifyProperties(p)
    for _,def in ipairs(env.GetControls(p)) do c[def.Name]={String=def.DefaultValue or ""} end
    env.Properties,env.Controls=p,c
    for i=1,#env.GetPages(p) do
        p.page_index={Value=i}
        local layout=env.GetControlLayout(p)
        for id in pairs(layout) do assert(c[id],id) end
    end
    chunk()
    return c,p
end
local function node(category,op,settings)
    local config={Category=category,[category.." node"]=op}
    for k,v in pairs(settings or {}) do config[k]=v end
    return new(config)
end
local start=node("Q-SYS","UCI control",{["Control ID"]="StartMeeting",Caption="Start meeting",["Panel order"]=1})
local status=node("Q-SYS","UCI control",{["Control ID"]="RoomStatus",Caption="Room status",Widget="Text display",["Panel order"]=2})
local message,props=node("Values","Text",{Text="Meeting in progress"})
local set=node("Q-SYS","Set control")
local event=node("Q-SYS","When control changes")
local unused=node("Values","Number")
local builder=new({["Node Type"]="Build Plugin",["Plugin title"]="Room Status"})
local second=new({["Node Type"]="Build Plugin",["Plugin title"]="Second"})
local function wire(from,to) to.String=from.String end
wire(start.NodeOut,event.In1);wire(status.NodeOut,set.In1);wire(message.NodeOut,set.In2)
wire(set.NodeOut,event.In2);wire(event.NodeOut,builder.Program);wire(event.NodeOut,second.Program)
local function click(c) c.EventHandler(c) end

dropNext=true
click(builder.Validate)
advance(2.0)
assert(builder.BuildStatus.String=="Graph valid. 5 nodes, 2 UCI controls.")
assert(builder.LiveCode.String=="" and not next(files))
assert(not requests["FlowNodes.VisualLua.2."..unused.NodeOut.String])
click(builder.Generate);click(second.Validate)
advance(0.6)
local generated=builder.GeneratedCode.String
assert(generated==read("Room Status.qplug"))
assert(second.BuildStatus.String=="Graph valid. 5 nodes, 2 UCI controls.")
assert(files[builder.BuildStatus.String:match("^Saved (.*)$")]==generated and builder.BuildVersion.String=="1")
click(builder.GeneratePanel)
advance(0.6)
assert(builder.GeneratedCode.String:find('Flow Nodes~Preview~Room Status',1,true))
assert(builder.BuildVersion.String=="1" and builder.PreviewVersion.String=="1")
props.Text.Value="Room is booked"
click(builder.Preview);advance(0.6)
local controls={StartMeeting={},RoomStatus={}}
assert(load(builder.LiveCode.String,"live","t",{Controls=controls}))()
controls.StartMeeting.EventHandler(controls.StartMeeting)
assert(controls.RoomStatus.String=="Room is booked")
local first=builder.LiveCode.String
click(builder.Preview);advance(0.6);assert(builder.LiveCode.String~=first)
-- A later click supersedes any in-flight snapshot from this builder.
delayAnswer=0.4
click(builder.Generate)
builder.Program.String="invalid"
click(builder.Validate)
advance(1)
assert(builder.BuildStatus.String:find("running Visual Node",1,true) and builder.BuildVersion.String=="1")
delayAnswer=0
builder.Program.String="n-00000000-0000-0000-0000-000000000000"
click(builder.Validate);advance(5)
assert(builder.BuildStatus.String:find("running Visual Node",1,true))
wire(event.NodeOut,builder.Program);wire(event.NodeOut,event.In2)
click(builder.Validate);advance(0.7)
assert(builder.BuildStatus.String:find("Wire cycle",1,true))
wire(set.NodeOut,event.In2);set.In2.String=""
click(builder.Validate);advance(0.7)
assert(builder.BuildStatus.String:find("Set control → Value needs a wire",1,true))
wire(message.NodeOut,set.In2)
fileAccess=false
click(builder.Generate);advance(0.7)
assert(builder.BuildStatus.String:find("media unavailable",1,true) and builder.BuildVersion.String=="2")
assert(builder.GeneratedCode.String:find("Room is booked",1,true))
assert(not queue[1])
print("PASS: native graph discovery, two simultaneous builders, missing wires, cycle, stale replies, retry, preview and standalone export")
