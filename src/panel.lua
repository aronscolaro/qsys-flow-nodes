-- Q-SYS design-time definitions shared by the editor and the generated plugin.
local LIMIT = 8
local SELECTOR, DISPLAY, PLAYER = "UCI Selector", "Display", "Generated"
local PINS, TCP, DEMO = "Control Pins", "TCP Lines", "Simulator"
local defaults = {
    mode = PINS, host = "", port = 23, ending = "CR",
    command = "INPUT {input}", query = "INPUT?", response = "INPUT={input}", poll = 5
}
local defaultRows = { { "Laptop", "HDMI 1" }, { "Wireless", "HDMI 2" } }
local colors = {
    ink = { 22, 34, 45 }, panel = { 33, 47, 62 }, field = { 47, 64, 80 },
    text = { 244, 247, 250 }, dim = { 182, 199, 210 }, active = { 0, 137, 132 }
}

PluginInfo = {
    Name = spec.name and ("Flow Nodes~Generated~" .. spec.name) or "Flow Nodes~Flow Node",
    Id = spec.id or "9619fc34-da74-48a2-a998-19a1c2ce682c",
    Version = spec.version or "1.0.0.0", BuildVersion = spec.version or "1.0.0.0",
    Author = developerCredit,
    Description = spec.name and "Source selection with confirmed display feedback." or
        "Build a source selector and a display in the schematic, then generate a standalone Q-SYS plugin."
}

local function property(props, key, fallback)
    local item = props and props[key]
    if item and item.Value ~= nil then return item.Value end
    return fallback
end

local function nodeRole(props)
    if spec.name then return PLAYER end
    return property(props, "Node Type", SELECTOR)
end

local deviceFields = {
    { "mode", "Display Connection", "enum", { PINS, TCP, DEMO } },
    { "host", "TCP Host", "string" }, { "port", "TCP Port", "integer", 1, 65535 },
    { "ending", "Line Ending", "enum", { "CR", "LF", "CRLF" } },
    { "command", "Select Command", "string" }, { "query", "Status Query", "string" },
    { "response", "Input Reply", "string" }, { "poll", "Poll Seconds", "integer", 1, 300 }
}

function GetProperties()
    local props = {}
    if not spec.name then
        props[#props + 1] = { Name = "Node Type", Type = "enum", Choices = { SELECTOR, DISPLAY }, Value = SELECTOR }
    end
    for _, f in ipairs(deviceFields) do
        local p = { Name = f[2], Type = f[3], Value = (spec.device or defaults)[f[1]] }
        if p.Type == "enum" then p.Choices = f[4] end
        if p.Type == "integer" then p.Min, p.Max = f[4], f[5] end
        props[#props + 1] = p
    end
    return props
end

function RectifyProperties(props)
    local r = nodeRole(props)
    local transport = property(props, "Display Connection", (spec.device or defaults).mode)
    for _, f in ipairs(deviceFields) do
        if props[f[2]] then props[f[2]].IsHidden = r == SELECTOR or (f[1] ~= "mode" and transport ~= TCP) end
    end
    return props
end

function GetPrettyName(props) return spec.name or nodeRole(props) end
function GetColor(props) return nodeRole(props) == DISPLAY and { 80, 114, 146 } or colors.active end

local function pages(r)
    if r == DISPLAY then return { "Display" } end
    if r == PLAYER then return { "UCI", "Display" } end
    return { "UCI", "Sources", "Build" }
end

function GetPages(props)
    local result = {}
    for _, name in ipairs(pages(nodeRole(props))) do result[#result + 1] = { name = name } end
    return result
end

local function definitions(r, mode)
    local list, names = {}, {}
    local function add(id, kind, fields, pin, pretty)
        local c = { Name = id, ControlType = kind, Count = 1 }
        for k, v in pairs(fields or {}) do c[k] = v end
        if pin then c.UserPin, c.PinStyle = true, pin end
        list[#list + 1], names[id] = c, pretty or id
    end
    local function input(id, value, pin, name)
        add(id, "Text", { DefaultValue = value or "" }, pin, name)
    end
    local function output(id, pin, name)
        add(id, "Indicator", { IndicatorType = "Text" }, pin, name)
    end
    local function trigger(id, pin, name)
        add(id, "Button", { ButtonType = "Trigger" }, pin, name)
    end
    if r ~= DISPLAY then
        local rows = spec.rows or defaultRows
        for i = 1, LIMIT do
            local row = rows[i] or {}
            add("Source" .. i, "Button", { ButtonType = "Toggle" }, "Both", "UCI~Source " .. i)
            if r == SELECTOR then
                input("Label" .. i, row[1], nil, "Sources~Button label " .. i)
                input("Value" .. i, row[2], nil, "Sources~Input value " .. i)
            end
        end
        output("CurrentSource", "Output", "UCI~Active source")
        output("SelectionStatus", "Output", "UCI~Selection status")
        add("Timeout", "Knob", { ControlUnit = "Integer", Min = 1, Max = 60, DefaultValue = spec.timeout or 5 },
            nil, "Settings~Confirmation timeout")
    end
    if r == SELECTOR then
        output("Command", "Output", "Flow~Command")
        input("ActiveInput", "", "Input", "Flow~Active Input")
        input("PluginName", "Meeting Room Display")
        trigger("Generate")
        output("BuildStatus")
        output("GeneratedCode")
        input("BuildVersion", "0")
    end
    if r == DISPLAY then
        input("Command", "", "Input", "Flow~Command")
        output("ActiveInput", "Output", "Flow~Active Input")
    end
    if r ~= SELECTOR then
        output("DeviceStatus", "Output", "Display~Connection status")
        output("ActualInput", "Output", "Display~Active input value")
        if mode == PINS then
            output("DeviceCommand", "Output", "Device~Select input")
            trigger("SendCommand", "Output", "Device~Send trigger")
            input("DeviceFeedback", "", "Input", "Device~Reported input")
            trigger("Report", "Input", "Device~Report trigger")
        elseif mode == DEMO then
            input("SimulatedInput", "HDMI 1", nil, "Simulator~Actual input")
            add("IgnoreCommands", "Button", { ButtonType = "Toggle" }, nil, "Simulator~Ignore commands")
        end
    end
    return list, names
end

function GetControls(props)
    local list = definitions(nodeRole(props), property(props, "Display Connection", (spec.device or defaults).mode))
    return list
end

function GetControlLayout(props)
    local r = nodeRole(props)
    local page = pages(r)[property(props, "page_index", 1)] or pages(r)[1]
    local mode = property(props, "Display Connection", (spec.device or defaults).mode)
    local _, names = definitions(r, mode)
    local layout, graphics = {}, {}
    for id, name in pairs(names) do layout[id] = { Style = "None", PrettyName = name } end
    local function text(value, x, y, w, h, size, color)
        graphics[#graphics + 1] = { Type = "Label", Text = value, Position = { x, y }, Size = { w, h },
            FontSize = size or 14, Color = color or colors.text, HTextAlign = "Left", VTextAlign = "Center" }
    end
    local function widget(id, style, x, y, w, h, extra)
        local item = { Style = style, PrettyName = names[id], Position = { x, y }, Size = { w, h },
            Color = colors.field, TextColor = colors.text, FontSize = 15, CornerRadius = 5, Margin = 3 }
        for k, v in pairs(extra or {}) do item[k] = v end
        layout[id] = item
    end
    local function readout(id, x, y, w, h)
        widget(id, "Text", x, y, w, h, { IsReadOnly = true, TextBoxStyle = "NoBackground", HTextAlign = "Left" })
    end
    local function button(id, label, x, y, w, h, toggle)
        widget(id, "Button", x, y, w, h, { ButtonStyle = toggle and "Toggle" or "Trigger",
            ButtonVisualStyle = "Flat", Legend = label, IsBold = true, Color = colors.active,
            UnlinkOffColor = true, OffColor = colors.field })
    end
    local height = page == "Sources" and 510 or (page == "UCI" and 485 or 365)
    graphics[1] = { Type = "GroupBox", Text = "", Position = { 0, 0 }, Size = { 620, height + 24 },
        Fill = colors.ink, StrokeWidth = 0, ZOrder = -10 }
    if page == "UCI" then
        text("Video source", 22, 13, 565, 42, 26)
        for i = 1, LIMIT do
            local row = (spec.rows or defaultRows)[i] or {}
            local x, y = 22 + ((i - 1) % 2) * 291, 68 + math.floor((i - 1) / 2) * 72
            button("Source" .. i, row[1] ~= "" and row[1] or ("Source " .. i), x, y, 280, 60, true)
        end
        text("Active source", 22, 369, 155, 26, 14, colors.dim)
        readout("CurrentSource", 178, 363, 410, 35)
        readout("SelectionStatus", 22, 414, 570, 44)
    elseif page == "Sources" then
        text("Sources", 22, 12, 540, 41, 26)
        text("Button label", 22, 62, 275, 23, 14, colors.dim)
        text("Input value", 315, 62, 275, 23, 14, colors.dim)
        for i = 1, LIMIT do
            local y = 91 + (i - 1) * 39
            widget("Label" .. i, "Text", 22, y, 279, 32)
            widget("Value" .. i, "Text", 315, y, 279, 32)
        end
        text("Confirmation timeout (seconds)", 22, 417, 330, 33, 14, colors.dim)
        widget("Timeout", "Text", 355, 417, 80, 33)
        readout("SelectionStatus", 22, 458, 575, 38)
    elseif page == "Build" then
        text("Generate plugin", 22, 12, 550, 42, 26)
        text("Plugin name", 22, 67, 300, 22, 14, colors.dim)
        widget("PluginName", "Text", 22, 91, 365, 40)
        button("Generate", "Generate Plugin", 400, 91, 195, 40)
        readout("BuildStatus", 22, 143, 575, 60)
        text("Generated Lua", 22, 214, 500, 24, 14, colors.dim)
        widget("GeneratedCode", "Text", 22, 246, 575, 95,
            { IsReadOnly = true, TextBoxStyle = "Normal", WordWrap = false, HTextAlign = "Left", FontSize = 11 })
    else
        text("Display", 22, 12, 540, 42, 26)
        text(mode, 22, 64, 565, 25, 15, colors.dim)
        readout("DeviceStatus", 22, 100, 575, 45)
        text("Reported input", 22, 162, 165, 30, 14, colors.dim)
        readout("ActualInput", 196, 157, 396, 40)
        if mode == DEMO then
            text("Simulated input", 22, 228, 272, 23, 14, colors.dim)
            widget("SimulatedInput", "Text", 22, 257, 275, 41)
            button("IgnoreCommands", "Ignore commands", 317, 257, 275, 41, true)
        elseif mode == PINS then
            text("Select input", 22, 225, 272, 23, 14, colors.dim)
            text("Reported input", 315, 225, 272, 23, 14, colors.dim)
            readout("DeviceCommand", 22, 255, 275, 41)
            widget("DeviceFeedback", "Text", 315, 255, 275, 41)
        else
            text(property(props, "TCP Host", (spec.device or defaults).host), 22, 237, 570, 38, 16)
        end
        if r == PLAYER then
            text("Confirmation timeout (seconds)", 22, 312, 327, 32, 14, colors.dim)
            widget("Timeout", "Text", 354, 312, 80, 32)
        end
    end
    text(developerCredit,22,height,575,19,11,colors.dim)
    return layout, graphics
end
