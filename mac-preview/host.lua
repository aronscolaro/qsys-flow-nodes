-- The Mac host executes the generated chunk and simulates its Q-SYS controls and timers.
local session, consolePath
local clock = previewClock or os.clock
local function record(s, name, value)
    s.sequence = s.sequence + 1
    s.history[#s.history+1] = {number=s.sequence, name=name, value=value == nil and "" or tostring(value)}
    if #s.history > 80 then table.remove(s.history,1) end
end

local function bounded(fn, ...)
    local start = os.clock()
    local function checkpoint()
        if os.clock()-start > 0.45 then error("Local preview stopped a long-running callback. Check your loop condition.",0) end
    end
    debug.sethook(checkpoint,"",10000)
    local ok, a, b = pcall(fn,...)
    debug.sethook()
    if not ok then error(tostring(a),0) end
    return a,b
end

local function timerService(s)
    local service = {Now=clock}
    function service.New()
        local t = {}
        function t:Start(period)
            if type(period) ~= "number" or period <= 0 then error("Timer interval must be above zero.") end
            s.timers[self] = {due=clock()+period,period=period}
        end
        function t:Stop() s.timers[self] = nil end
        return t
    end
    function service.CallAfter(fn, seconds)
        if type(fn) ~= "function" or type(seconds) ~= "number" or seconds < 0 then error("After delay needs a callback and nonnegative seconds.") end
        s.timers[{EventHandler=fn}] = {due=clock()+seconds}
    end
    return service
end

local function environment(s, controls)
    local env = {Controls=controls, Timer=timerService(s), _VERSION=_VERSION}
    for _, k in ipairs({"assert","error","getmetatable","ipairs","next","pairs","pcall","rawequal","rawget","rawlen","rawset",
        "select","setmetatable","tonumber","tostring","type","xpcall","math","string","table","utf8"}) do
        local value = _G[k]
        if type(value)=="table" then
            env[k]={}
            for name, part in pairs(value) do env[k][name]=part end
        else env[k] = value end
    end
    env.os = {clock=os.clock, time=os.time, date=os.date, difftime=os.difftime}
    env.print = function(...)
        local args = {}
        for i=1,select("#",...) do args[i]=tostring(select(i,...)) end
        record(s,"print",table.concat(args,"  "))
    end
    env._G = env
    env.require = function(name)
        if name=="math" or name=="string" or name=="table" or name=="utf8" or name=="os" then return env[name] end
        error("Module '"..tostring(name).."' is unavailable in the local preview. Test it in Q-SYS Designer or on a Core.",2)
    end
    local hardware = {TcpSocket=true,UdpSocket=true,HttpClient=true,Component=true,NamedControl=true,SerialPorts=true,Uci=true,
        Notifications=true,ControlsRef=true}
    return setmetatable(env,{__index=function(_,key)
        if hardware[key] then error(key .. " requires Q-SYS Designer or a Core. You can export this automation.",2) end
    end})
end

local function setValue(def,d,key,value)
    if key=="Boolean" then
        d.Boolean=not not value; d.Value=d.Boolean and 1 or 0; d.Position=d.Value
    elseif key=="Value" or key=="Position" then
        local v=assert(tonumber(value),"Expected a number")
        local lo,hi=def.Min or 0,def.Max or 1
        if key=="Position" then v=lo+math.min(1,math.max(0,v))*(hi-lo) end
        if def.ControlType=="Knob" then v=math.min(hi,math.max(lo,v)); if def.ControlUnit=="Integer" then v=math.floor(v+0.5) end end
        d.Value=v; d.Position=hi>lo and (v-lo)/(hi-lo) or 0; d.Boolean=v~=0
        if def.ControlType=="Knob" then d.String=tostring(v) end
    else d[key]=value end
end

local function snapshot(s)
    local widgets,values = {},{}
    for _,def in ipairs(s.defs) do
        local id=def.Name
        local d,item=s.data[id],s.layout[id] or {}
        local choices={}
        if type(d.Choices)=="table" then for _,c in ipairs(d.Choices) do choices[#choices+1]=tostring(c) end end
        local label=item.PrettyName or id
        widgets[#widgets+1]={id=id, label=tostring(d.Legend or item.Legend or label:match("([^~]+)$") or id),
            style=item.Style or "None", button=def.ButtonType or "", readOnly=def.ControlType=="Indicator" or item.IsReadOnly==true,
            min=def.Min or 0,max=def.Max or 1,integer=def.ControlUnit=="Integer",value=d.Value,boolean=d.Boolean,
            text=tostring(d.String or ""),choices=choices,hidden=d.IsInvisible==true,disabled=d.IsDisabled==true}
        values[id]=d.String
    end
    return {title=s.title, widgets=widgets, values=values, history=s.history, hasTimers=next(s.timers)~=nil, sequence=s.sequence}
end

function stopSimulation() session=nil; return true end

function startSimulation(code)
    session=nil
    local s={controls={},data={},timers={},history={},sequence=0}
    local design=environment(s)
    local function loadStage(env)
        local fn=assert(load(code,"@generated.qplug","t",env))
        bounded(fn)
    end
    loadStage(design)
    local props={}
    for _,p in ipairs(design.GetProperties and bounded(design.GetProperties) or {}) do props[p.Name]=p end
    if design.RectifyProperties then bounded(design.RectifyProperties,props) end
    s.defs=bounded(design.GetControls,props)
    s.layout=bounded(design.GetControlLayout,props)
    s.title=bounded(design.GetPrettyName,props)
    for _,def in ipairs(s.defs) do
        local id=def.Name
        local d={String="",Boolean=false,Value=0,Position=0}
        if type(def.DefaultValue)=="string" then d.String=def.DefaultValue
        elseif type(def.DefaultValue)=="number" then setValue(def,d,"Value",def.DefaultValue)
        elseif type(def.DefaultValue)=="boolean" then setValue(def,d,"Boolean",def.DefaultValue) end
        s.data[id]=d
        s.controls[id]=setmetatable({},{
            __index=d,
            __newindex=function(_,key,value)
                setValue(def,d,key,value)
                if key~="EventHandler" then record(s,id.."."..key,value) end
            end
        })
    end
    local runtime=environment(s,s.controls)
    runtime.Properties=props
    loadStage(runtime)
    session=s
    return snapshot(s)
end

function simulateInput(event)
    local s=assert(session,"Run the automation first.")
    local d=assert(s.data[event.id],"Unknown control.")
    local item=s.layout[event.id] or {}
    local def
    for _,v in ipairs(s.defs) do if v.Name==event.id then def=v; break end end
    if d.IsInvisible or d.IsDisabled or def.ControlType=="Indicator" or item.IsReadOnly then return snapshot(s) end
    if def.ControlType=="Button" then
        local active
        if def.ButtonType=="Toggle" then active=not d.Boolean
        elseif def.ButtonType=="Momentary" then active=event.value==true
        else active=true end
        setValue(def,d,"Boolean",active)
    elseif def.ControlType=="Knob" then setValue(def,d,"Value",event.value)
    else setValue(def,d,"String",tostring(event.value or "")) end
    record(s,event.id .. (d.EventHandler and ".EventHandler" or ".input"),nil)
    if d.EventHandler then bounded(d.EventHandler,s.controls[event.id]) end
    if def.ButtonType=="Trigger" then setValue(def,d,"Boolean",false) end
    return snapshot(s)
end

function tickSimulation()
    local s=session
    if not s then return false end
    local now,pending=clock(),{}
    for timer,job in pairs(s.timers) do if job.due<=now then pending[#pending+1]={timer,job} end end
    if #pending==0 then return false end
    for _,entry in ipairs(pending) do
        local timer,job=entry[1],entry[2]
        if s.timers[timer]==job then
            if job.period then job.due=now+job.period else s.timers[timer]=nil end
            if timer.EventHandler then bounded(timer.EventHandler,timer) end
        end
    end
    return snapshot(s)
end

-- Keep the Terminal console entry points available alongside the visual editor.
function openPreview(path)
    consolePath=path
    local f=assert(io.open(path,"rb")); local source=f:read("*a"); f:close()
    return startSimulation(source)
end
function pressControl(id) return simulateInput({id=id,value=true}) end
function resetPreview() return openPreview(consolePath) end

local pluginArgument=...
if pluginArgument then
    local initial=openPreview(pluginArgument)
    print(_VERSION .. " | " .. initial.title)
    print("Initial RoomStatus.String = " .. string.format("%q",initial.values.RoomStatus))
    for _,event in ipairs(pressControl("StartMeeting").history) do print(event.name,event.value) end
end
