-- Embedded in an exported plugin. title and widgets are private to its design-time helpers.
function GetPrettyName() return title end
function GetColor() return { 40, 116, 116 } end
-- Designer calls this even when the generated panel has no settings.
function GetProperties() return {} end
function GetPages() return { { name = "UCI" } } end
function GetControls()
    local list = {}
    for _, w in ipairs(widgets) do
        local c = { Name = w.id, Count = 1 }
        if w.style == "Button" then
            c.ControlType, c.ButtonType = "Button", w.subtype
        elseif w.style == "Fader" or w.style == "Knob" then
            c.ControlType = "Knob"
            c.ControlUnit = w.style == "Knob" and "Integer" or "Float"
            c.Min, c.Max, c.DefaultValue = w.min, w.max, math.min(w.max, math.max(w.min, 0))
        elseif w.subtype == "input" then
            c.ControlType, c.DefaultValue = "Text", ""
        else
            c.ControlType, c.IndicatorType = "Indicator", w.subtype
        end
        if w.pin ~= "None" then c.UserPin, c.PinStyle = true, w.pin end
        list[#list + 1] = c
    end
    return list
end

function GetControlLayout()
    local height = 89 + math.ceil(#widgets / 2) * 93
    local graphics = {
        { Type = "GroupBox", Text = "", Position = {0,0}, Size = {600,height},
            Fill = {26,38,49}, StrokeWidth = 0, ZOrder = -10 },
        { Type = "Label", Text = title, Position = {18,12}, Size = {560,36}, FontSize = 23,
            Color = {245,247,248}, HTextAlign = "Left" },
        { Type = "Label", Text = PluginInfo.Author, Position = {18,height-23}, Size = {560,18}, FontSize = 11,
            Color = {199,213,220}, HTextAlign = "Left" }
    }
    local layout = {}
    for i, w in ipairs(widgets) do
        local x, y = 18 + ((i-1) % 2)*286, 58 + math.floor((i-1)/2)*93
        local item = { PrettyName = "UCI~" .. w.label, Style = w.style, Position = {x,y+24},
            Size = {270,47}, FontSize = 16, Color = {39,109,116}, TextColor = {245,247,248} }
        if w.style == "Button" then
            item.Legend, item.ButtonStyle = w.label, w.subtype
            item.ButtonVisualStyle, item.CornerRadius = "Flat", 5
        else
            graphics[#graphics+1] = { Type = "Label", Text = w.label, Position = {x,y}, Size = {270,22},
                FontSize = 13, Color = {199,213,220}, HTextAlign = "Left" }
            if w.style == "Text" then item.IsReadOnly = w.subtype == "Text" end
            if w.style == "Knob" or w.style == "Led" then item.Size = {46,46} end
            if w.style == "ListBox" then item.Size = {270,62} end
        end
        layout[w.id] = item
    end
    return layout, graphics
end
