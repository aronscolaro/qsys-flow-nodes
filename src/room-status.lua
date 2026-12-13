-- Mirrors the five operation nodes and their wires in Visual Lua.qsys.
return {
    Start = {op="UCI control", fields={["Control ID"]="StartMeeting", Caption="Start meeting", ["Panel order"]=1}},
    Status = {op="UCI control", fields={["Control ID"]="RoomStatus", Caption="Room status", Widget="Text display", ["Panel order"]=2}},
    Message = {op="Text", fields={Text="Meeting in progress"}},
    SetStatus = {op="Set control", inputs={In1="Status",In2="Message"}},
    WhenPressed = {op="When control changes", inputs={In1="Start",In2="SetStatus"}}
}, {Program="WhenPressed"}
