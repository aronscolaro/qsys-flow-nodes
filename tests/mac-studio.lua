-- Exercise the files shipped in the Mac app against their own Lua interpreter.
local json=require("dkjson")
local resources=assert(arg[1],"Pass the application's Contents/Resources directory.")
local function read(path)
    local f=assert(io.open(path,"rb"))
    local value=f:read("*a")
    f:close()
    return value
end
local time=100
previewClock=function() return time end
dofile(resources.."/host.lua")
dofile(resources.."/studio.lua")
local meta=loadStudio(resources)
local function blank()
    return {format="FlowNodes/1",name="Mac test",nodes={},revision=0}
end
local function add(doc,op,fields,...)
    local inputs={}
    for i,child in pairs({...}) do inputs["In"..i]=child.id end
    local node={id="n"..(#doc.nodes+1),op=op,fields=fields or {},inputs=inputs,x=20,y=40}
    doc.nodes[#doc.nodes+1]=node
    return node
end
local function fails(fn,fragment)
    local ok,err=pcall(fn)
    assert(not ok and tostring(err):find(fragment,1,true),tostring(err))
end
local function widget(state,id)
    for _,w in ipairs(state.widgets) do if w.id==id then return w end end
    error("Missing widget "..id)
end

assert(#meta.catalog==43 and checkDocument(blank()))
fails(function() runDocument(blank()) end,"Add an event")
local doc=blank()
local message=add(doc,"Show message",{Message='Room "A" · ready\n✓'})
local button=add(doc,"On button press",{},message)
local state=runDocument(doc)
assert(#state.widgets==2 and state.values.Status=="")
for i=1,2 do
    state=pressControl("Button")
    assert(state.values.Status==message.fields.Message and #state.history==2*i)
    assert(state.history[2*i-1].name=="Button.EventHandler" and state.history[2*i].name=="Status.String")
end
local value=add(doc,"Number",{["Number literal"]="12"})
message.inputs.In1=value.id
assert(runDocument(doc).values.Status=="")
assert(pressControl("Button").values.Status=="12")
doc.revision=6
local built=buildDocument(doc)
assert(built.revision==7 and built.source:find("1.0.7.1",1,true))
assert(startSimulation(built.source).values.Status=="")
assert(pressControl("Button").values.Status=="12")
stopSimulation()
fails(function() pressControl("Button") end,"Run the automation first")

local delayed=json.decode(read("mac-preview/Delayed Room Status.flownodes"))
for _,source in ipairs({buildDocument(delayed).source, buildDocument(meta.example).source}) do
    state=startSimulation(source)
    assert(state.values.RoomStatus=="")
    state=pressControl("StartMeeting")
    if state.hasTimers then
        assert(state.values.RoomStatus=="" and not tickSimulation())
        time=time+1.99
        assert(not tickSimulation())
        time=time+0.02
        state=assert(tickSimulation())
        assert(not state.hasTimers)
    end
    assert(state.values.RoomStatus=="Meeting in progress")
end
runDocument(delayed)
assert(pressControl("StartMeeting").hasTimers)
assert(not runDocument(delayed).hasTimers)
time=time+3
assert(not tickSimulation())

doc=blank()
local widgetTypes=meta.properties.Widget.choices
assert(#widgetTypes==10)
for i,kind in ipairs(widgetTypes) do
    add(doc,"UCI control",{Widget=kind,["Panel order"]=i,["Control ID"]="w"..i,Minimum=-10,Maximum=20})
end
local combo,list=doc.nodes[7],doc.nodes[8]
local choices=add(doc,"Table",{},add(doc,"Table entries",{},add(doc,"Text",{Text="One"}),add(doc,"Text",{Text="Two"})))
for _,ctrl in ipairs({combo,list}) do add(doc,"Set control",{["Control field"]="Choices"},ctrl,choices) end
local led=doc.nodes[10]
add(doc,"When control changes",{},doc.nodes[2],add(doc,"Set control",{["Control field"]="Boolean"},led,
    add(doc,"Read control",{["Control field"]="Boolean"},doc.nodes[2])))
state=runDocument(doc)
assert(#state.widgets==10 and widget(state,"w4").min==-10 and widget(state,"w5").integer)
assert(not widget(pressControl("w1"),"w1").boolean)
assert(widget(pressControl("w2"),"w10").boolean and not widget(pressControl("w2"),"w10").boolean)
assert(widget(simulateInput({id="w3",value=true}),"w3").boolean)
assert(not widget(simulateInput({id="w3",value=false}),"w3").boolean)
assert(widget(simulateInput({id="w4",value=9.25}),"w4").value==9.25)
assert(widget(simulateInput({id="w4",value=200}),"w4").value==20)
assert(widget(simulateInput({id="w5",value=7.8}),"w5").value==8)
for i=6,8 do
    local id="w"..i
    if i>6 then assert(table.concat(widget(state,id).choices,",")=="One,Two") end
    assert(simulateInput({id=id,value="Two"}).values[id]=="Two")
end
assert(widget(state,"w9").readOnly and widget(state,"w10").readOnly)
assert(simulateInput({id="w9",value="ignored"}).values.w9=="")
local yes=add(doc,"Boolean")
add(doc,"Set control",{["Control field"]="IsDisabled"},doc.nodes[2],yes)
add(doc,"Set control",{["Control field"]="IsInvisible"},doc.nodes[3],yes)
add(doc,"Set control",{["Control field"]="Legend"},doc.nodes[1],add(doc,"Text",{Text="Run scene"}))
state=runDocument(doc)
assert(widget(state,"w1").label=="Run scene" and widget(state,"w2").disabled and widget(state,"w3").hidden)
assert(not widget(pressControl("w2"),"w2").boolean and not widget(pressControl("w3"),"w3").boolean)

doc=blank()
local trigger=add(doc,"UCI control")
local unwired=add(doc,"Set control")
add(doc,"When control changes",{},add(doc,"Boolean"),unwired)
local delay=add(doc,"After delay",{},trigger,unwired)
local issues=diagnoseDocument(doc)
assert(#issues==4 and checkDocument(doc))
assert(issues[1].node==unwired.id and issues[4].node==delay.id and issues[4].message:find("Seconds needs a number",1,true))
fails(function() runDocument(doc) end,"needs a wire")
doc=blank()
local recursion=add(doc,"Scope")
recursion.inputs.In1=recursion.id
fails(function() buildDocument(doc) end,"Wire cycle")
recursion.inputs.In1="absent"
fails(function() checkDocument(doc) end,"missing node")
doc.nodes={wrong=recursion}
fails(function() checkDocument(doc) end,"ordered list")
doc=blank()
add(doc,"Call API",{["API preset"]="Component.New"})
fails(function() runDocument(doc) end,"requires Q-SYS")
assert(buildDocument(doc).source:find("Component.New()",1,true))
doc=blank()
add(doc,"While",{},add(doc,"Boolean"))
fails(function() runDocument(doc) end,"long-running callback")
assert(runDocument(meta.example).values.RoomStatus=="")

-- Repeating timers can stop themselves. Due work in an old simulation is discarded.
local template=buildDocument(delayed).source
local timerCode=template..[[
if Controls then
    local timer=Timer.New()
    local count=0
    timer.EventHandler=function()
        count=count+1
        Controls.RoomStatus.String=tostring(count)
        if count==2 then timer:Stop() end
    end
    timer:Start(0.5)
end
]]
assert(startSimulation(timerCode).hasTimers)
time=time+0.5
assert(tickSimulation().values.RoomStatus=="1")
time=time+0.5
state=tickSimulation()
assert(state.values.RoomStatus=="2" and not state.hasTimers)
assert(openPreview(resources.."/Room Status.qplug").values.RoomStatus=="")
assert(pressControl("StartMeeting").values.RoomStatus=="Meeting in progress" and resetPreview().values.RoomStatus=="")
print("PASS: Mac editor, compiled callbacks, double press, timer scheduling and restart, all 10 UCI widgets, diagnostics, events, export and console")
