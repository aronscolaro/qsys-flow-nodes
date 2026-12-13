-- Run from the package directory with Lua 5.3 and dkjson on LUA_PATH.
local json = require("dkjson")
local editor = assert(io.open("Flow Nodes.qplug", "rb"))
local source = editor:read("*a")
editor:close()
local now, timers, sockets = 100, {}, {}
local Timer = { Now = function() return now end }
function Timer.New()
    local t = {}
    function t:Start(period) self.period, self.next = period, now + period end
    function t:Stop() self.next = nil end
    timers[#timers + 1] = t
    return t
end
local function advance(delta)
    local finish = now + delta
    while true do
        local nextTimer
        for _, t in ipairs(timers) do
            if t.next and t.next <= finish and (not nextTimer or t.next < nextTimer.next) then nextTimer = t end
        end
        if not nextTimer then break end
        now = nextTimer.next
        nextTimer.next = now + nextTimer.period
        nextTimer.EventHandler(nextTimer)
    end
    now = finish
end
local TcpSocket = { Events = { Connected = "connected", Data = "data", Closed = "closed", Error = "error" } }
function TcpSocket.New()
    local s = { BufferLength = 0, buffer = "", sent = {} }
    function s:Connect(host, port) self.host, self.port = host, port end
    function s:Write(bytes) assert(self.IsConnected); self.sent[#self.sent + 1] = bytes end
    function s:Read(n)
        local bytes = self.buffer:sub(1, n)
        self.buffer = self.buffer:sub(n + 1)
        self.BufferLength = #self.buffer
        return bytes
    end
    function s:data(bytes)
        self.buffer = self.buffer .. bytes
        self.BufferLength = #self.buffer
        self.EventHandler(self, TcpSocket.Events.Data)
    end
    sockets[#sockets + 1] = s
    return s
end
local function ctl(def)
    local v = def.DefaultValue
    local data = { String = type(v) == "string" and v or "", Value = type(v) == "number" and v or 0,
        Boolean = v == true, connected = {}, pulses = 0 }
    local function trigger(self)
        self.pulses = self.pulses + 1
        for _, dest in ipairs(data.connected) do if dest.EventHandler then dest.EventHandler(dest) end end
    end
    data.Trigger = trigger
    return setmetatable({}, {
        __index = data,
        __newindex = function(_, k, value)
            local changed = data[k] ~= value
            data[k] = value
            if k == "String" and changed then
                for _, dest in ipairs(data.connected) do
                    dest.String = value
                    if dest.EventHandler then dest.EventHandler(dest) end
                end
            end
        end
    })
end
local function event(c, k, value)
    if k then c[k] = value end
    assert(c.EventHandler)(c)
end
local function wire(out, input)
    out.connected[#out.connected + 1] = input
    input.String = out.String
    if input.EventHandler then input.EventHandler(input) end
end
local function make(code, overrides)
    local files = {}
    local e = setmetatable({ Timer = Timer, TcpSocket = TcpSocket,
        dir = { get = function() return {} end, create = function() end },
        require = function(lib) assert(lib == "rapidjson"); return json end }, { __index = _G })
    e.io = { open = function(path, mode)
        assert(path:match("^media/Flow Nodes/[^/]+%.qplug$"))
        if mode == "rb" then return files[path] and { close = function() end } end
        return { write = function(_, bytes) files[path] = bytes return true end, close = function() return true end }
    end }
    local run = assert(load(code, "plugin", "t", e))
    run()
    local p = {}
    for _, v in ipairs(e.GetProperties()) do p[v.Name] = v end
    for k, v in pairs(overrides or {}) do assert(p[k]).Value = v end
    e.RectifyProperties(p)
    local c, ds = {}, e.GetControls(p)
    for _, v in ipairs(ds) do assert(not c[v.Name]); c[v.Name] = ctl(v) end
    for i, page in ipairs(e.GetPages(p)) do
        assert(page.name)
        p.page_index = { Value = i }
        local layout, graphics = e.GetControlLayout(p)
        assert(#graphics > 0)
        for id in pairs(layout) do assert(c[id], id) end
    end
    e.Controls, e.Properties, e.files = c, p, files
    run()
    return e, c
end
local function graph(mode, extra)
    local props = { ["Node Type"] = "Display", ["Display Connection"] = mode }
    for k, v in pairs(extra or {}) do props[k] = v end
    local _, d = make(source, props)
    local se, s = make(source, { ["Node Type"] = "UCI Selector" })
    wire(s.Command, d.Command)
    wire(d.ActiveInput, s.ActiveInput)
    return s, d, se
end
local function tap(c) event(c, "Boolean", not c.Boolean) end
local s, d, env = graph("Simulator")
assert(s.Source1.Legend == "Laptop" and s.Source1.Boolean and not s.Source2.Boolean)
assert(s.Source3.IsInvisible and not s.Source1.IsDisabled)
tap(s.Source2)
assert(s.Source2.Boolean and s.CurrentSource.String == "Wireless")
event(d.SimulatedInput, "String", "HDMI 1")
assert(s.Source1.Boolean and not s.Source2.Boolean)
d.IgnoreCommands.Boolean = true
tap(s.Source2)
assert(s.SelectionStatus.String == "Waiting for Wireless" and s.Source1.Boolean)
advance(6)
assert(s.SelectionStatus.String == "No confirmation for Wireless" and not s.Source2.Boolean)
event(d.SimulatedInput, "String", "HDMI 2")
assert(s.Source2.Boolean and s.SelectionStatus.String == "Simulator")
d.IgnoreCommands.Boolean = false
event(s.Label3, "String", 'Document "Camera"')
assert(not s.Source1.IsDisabled, "An incomplete new row must not interrupt existing sources")
event(s.Value3, "String", "HDMI 3")
assert(not s.Source3.IsInvisible and not s.Source3.IsDisabled)
tap(s.Source3)
assert(s.Source3.Boolean)
event(s.Value3, "String", "HDMI 2")
assert(s.Source2.IsDisabled and s.SelectionStatus.String:find("Duplicate"))
event(s.Generate)
assert(s.BuildStatus.String:find("Duplicate"))
event(s.Value3, "String", "HDMI 3")
s.PluginName.String = "Training Room"
event(s.Generate)
assert(s.BuildStatus.String:find("^Saved media/Flow Nodes/"))
local first = s.GeneratedCode.String
assert(next(env.files) and select(2, next(env.files)) == first)
local ge, gc = make(first)
assert(ge.PluginInfo.Id ~= env.PluginInfo.Id and ge.PluginInfo.Name == "Flow Nodes~Generated~Training Room")
assert(ge.PluginInfo.Author=="Developed by Aron Scolaro - aronscolaro.com  |  GPLv3")
assert(not ge.Properties["Node Type"] and ge.Properties["Display Connection"].Value == "Simulator")
assert(gc.Source3.Legend == 'Document "Camera"' and not gc.Generate)
tap(gc.Source3)
assert(gc.CurrentSource.String == 'Document "Camera"')
event(s.Generate)
local nextVersion = make(s.GeneratedCode.String)
assert(nextVersion.PluginInfo.Version ~= ge.PluginInfo.Version and nextVersion.PluginInfo.Id == ge.PluginInfo.Id)
-- Break only the return wire. No stale device definition may produce a fresh export.
for i in pairs(d.ActiveInput.connected) do d.ActiveInput.connected[i] = nil end
event(s.Generate)
advance(5)
assert(s.GeneratedCode.String == "" and s.BuildStatus.String:find("did not reply"))
advance(9)
assert(s.Source1.IsDisabled and s.CurrentSource.String == "Unknown")
local p, pins = graph("Control Pins")
tap(p.Source2)
assert(pins.DeviceCommand.String == "HDMI 2" and pins.SendCommand.pulses == 1)
assert(not p.Source2.Boolean)
event(pins.DeviceFeedback, "String", "HDMI 2")
assert(p.Source2.Boolean)
tap(p.Source2)
assert(pins.SendCommand.pulses == 2 and p.SelectionStatus.String == "Waiting for Wireless")
event(pins.Report)
assert(p.SelectionStatus.String == "Control pin feedback")
event(pins.DeviceFeedback, "String", "")
assert(p.CurrentSource.String == "Unknown")
local ts, td = graph("TCP Lines", { ["TCP Host"] = "display.example", ["TCP Port"] = 5000,
    ["Line Ending"] = "CRLF", ["Select Command"] = "SET[{input}]", ["Status Query"] = "GET",
    ["Input Reply"] = "SRC[{input}]", ["Poll Seconds"] = 2 })
local sock = sockets[#sockets]
assert(sock.host == "display.example" and sock.port == 5000)
sock.IsConnected = true
sock.EventHandler(sock, TcpSocket.Events.Connected)
assert(sock.sent[1] == "GET\r\n")
tap(ts.Source2)
assert(sock.sent[2] == "SET[HDMI 2]\r\n" and sock.sent[3] == "GET\r\n")
sock:data("OK\r\nSRC[HD")
assert(not ts.Source2.Boolean)
sock:data("MI 2]\r\n")
assert(ts.Source2.Boolean)
sock:data("SRC[HDMI 1]\r\nSRC[HDMI 2]\r\n")
assert(ts.Source2.Boolean)
advance(10)
assert(td.DeviceStatus.String == "No recent display feedback" and ts.CurrentSource.String == "Unknown")
sock.IsConnected = false
sock.EventHandler(sock, TcpSocket.Events.Closed)
assert(not ts.Source2.Boolean and td.DeviceStatus.String == "Display offline")
event(ts.Generate)
local te, tc = make(ts.GeneratedCode.String)
assert(te.Properties["TCP Host"].Value == "display.example" and te.Properties["Input Reply"].Value == "SRC[{input}]")
local ss = sockets[#sockets]
ss.IsConnected = true; ss.EventHandler(ss, TcpSocket.Events.Connected)
tap(tc.Source1); ss:data("SRC[HDMI 1]\r\n")
assert(tc.Source1.Boolean and ss.sent[2] == "SET[HDMI 1]\r\n")
-- Config edits while a response is in flight belong to the next export.
local bs, bd = graph("Simulator")
bd.ActiveInput.connected[1] = nil
bs.PluginName.String = "Original Room"
event(bs.Generate)
local response = bd.ActiveInput.String
event(bs.Label1, "String", "Edited later")
bs.PluginName.String = "Different Room"
event(bs.ActiveInput, "String", response)
local before, initial = make(bs.GeneratedCode.String)
assert(before.PluginInfo.Name == "Flow Nodes~Generated~Original Room" and initial.Source1.Legend == "Laptop")
-- The file fallback must still contain the complete, loadable plugin.
local fs, _, fe = graph("Simulator")
fe.io.open = function() error("media unavailable") end
event(fs.Generate)
assert(fs.BuildStatus.String:find("Lua ready") and load(fs.GeneratedCode.String))
print("PASS: native roles, UCI control states, source editing, feedback, timeouts, pin and TCP transports, two-wire export, standalone runtime and file fallback")
