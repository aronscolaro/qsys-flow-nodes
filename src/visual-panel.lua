local VISUAL, BUILDER = "Visual Node", "Build Plugin"
local visualColors = {
    ["Q-SYS"] = {26,123,119}, ["Values"] = {58,113,156}, ["Logic and math"] = {93,100,163},
    ["Variables and tables"] = {121,91,149}, ["Functions"] = {156,97,54}, ["Program flow"] = {77,118,79}
}
local legacy = { props=GetProperties, rectify=RectifyProperties, name=GetPrettyName, color=GetColor,
    pages=GetPages, controls=GetControls, layout=GetControlLayout }
PluginInfo.Version, PluginInfo.BuildVersion = "2.1.1.0", "2.1.1.0"
PluginInfo.Description = "Build native Lua plugins with visual nodes, control wires and UCI widgets."

local function isVisual(r) return r == VISUAL or r == BUILDER end
local function operation(props)
    local g = property(props,"Category",categories[1])
    if not operations[g] then g = categories[1] end
    local op = property(props,g .. " node",operations[g][1])
    return catalog[op] and catalog[op].group == g and catalog[op] or catalog[operations[g][1]]
end
local function snapshotNode(props)
    local d, config = operation(props), {}
    for _, field in ipairs(d.fields) do config[field] = property(props,field,fields[field][2]) end
    return { op=d.name, fields=config, inputs={} }
end
local function englishSortKeys(map)
    local keys = {}
    for key in pairs(map) do keys[#keys+1] = key end
    table.sort(keys)
    return keys
end

function GetProperties()
    local props = legacy.props()
    props[1].Choices, props[1].Value = {VISUAL,BUILDER,SELECTOR,DISPLAY}, VISUAL
    props[#props+1] = { Name="Category", Type="enum", Choices=categories, Value=categories[1] }
    for _, groupName in ipairs(categories) do
        local ops = operations[groupName]
        props[#props+1] = { Name=groupName .. " node", Type="enum", Choices=ops, Value=ops[1] }
    end
    for _, name in ipairs(englishSortKeys(fields)) do
        local f = fields[name]
        local p = {Name=name,Type=f[1],Value=f[2]}
        if f[1] == "enum" then p.Choices=f[3]
        elseif f[1] == "integer" then p.Min, p.Max = f[3], f[4]
        elseif f[1] == "double" then p.Min, p.Max = -1000000000, 1000000000 end
        props[#props+1] = p
    end
    props[#props+1] = {Name="Plugin title",Type="string",Value="My Plugin"}
    return props
end
function RectifyProperties(props)
    legacy.rectify(props)
    local r, d = nodeRole(props), operation(props)
    local visible = {}
    for _, key in ipairs(d.fields) do visible[key] = true end
    local widget = property(props,"Widget",fields.Widget[2])
    if widget ~= "Fader" and widget ~= "Integer knob" then visible.Minimum, visible.Maximum = nil,nil end
    if d.name == "Call API" and property(props,"API preset","Custom") ~= "Custom" then visible["API name"] = nil end
    local function hide(name, hidden) if props[name] then props[name].IsHidden = hidden end end
    hide("Category",r ~= VISUAL)
    for _, g in ipairs(categories) do hide(g .. " node", r ~= VISUAL or g ~= d.group) end
    for key in pairs(fields) do hide(key, r ~= VISUAL or not visible[key]) end
    hide("Plugin title", r ~= BUILDER)
    if isVisual(r) then for _, f in ipairs(deviceFields) do hide(f[2],true) end end
    return props
end

local summaries = {["On button press"]="Control ID",["Show message"]="Message",["UCI control"]="Control ID",Text="Text",Number="Number literal",Name="Identifier",
    Boolean="Boolean value",Bytes="Bytes in hex",["Binary operation"]="Binary operator",["Unary operation"]="Unary operator",
    ["Call API"]="API name",["Call method"]="Method name",["Define function"]="Function name",["Local function"]="Function name",
    ["Read control"]="Control field",["Set control"]="Control field",Member="Member name",["Named component"]="Component name",
    ["Local variables"]="Identifiers",["For range"]="Identifier",["For each"]="Identifiers",Label="Label name",["Go to"]="Label name"}
function GetPrettyName(props)
    local r = nodeRole(props)
    if not isVisual(r) then return legacy.name(props) end
    if r == BUILDER then return "Build Plugin" end
    local d = operation(props)
    local key = summaries[d.name]
    if d.name == "Call API" and property(props,"API preset","Custom") ~= "Custom" then key = "API preset" end
    local detail = key and trimVisual(property(props,key,fields[key][2])) or ""
    detail = detail:gsub("%s+", " ")
    if #detail > 38 then
        local cut = 38
        while detail:byte(cut) >= 128 and detail:byte(cut) < 192 do cut = cut - 1 end
        detail = detail:sub(1,cut-1) .. "…"
    end
    return detail ~= "" and (d.name .. " · " .. detail) or d.name
end
function GetColor(props)
    local r = nodeRole(props)
    if r == VISUAL then return visualColors[operation(props).group] end
    return r == BUILDER and {34,83,96} or legacy.color(props)
end
function GetPages(props)
    local r = nodeRole(props)
    if r == BUILDER then return {{name="Build"},{name="Preview panel"}} end
    if r == VISUAL then return {{name="Node"}} end
    return legacy.pages(props)
end

local rootsForBuilder = {
    {"Program","Runtime statements"},{"Interface","Additional UCI controls"},{"Shared","Shared statements"},{"Designer","Design-time statements"}
}
local function visualControls(props)
    local controls, labels = {}, {}
    local function add(id, label, kind, pin, initial)
        local c = {Name=id,ControlType=kind,Count=1}
        if kind == "Indicator" then c.IndicatorType="Text"
        elseif kind == "Button" then c.ButtonType="Trigger"
        else c.DefaultValue=initial or "" end
        if pin then c.UserPin, c.PinStyle = true, pin end
        labels[id] = label
        controls[#controls+1] = c
    end
    if nodeRole(props) == BUILDER then
        for _, item in ipairs(rootsForBuilder) do add(item[1],item[1],"Text","Input") end
        add("PluginName","Plugin name","Text",nil,property(props,"Plugin title","My Plugin"))
        add("Validate","Check Graph","Button")
        add("Generate","Generate Plugin","Button")
        add("Preview","Run Preview","Button")
        add("GeneratePanel","Export Preview Panel","Button")
        add("LiveCode","Preview script","Indicator","Output")
        add("BuildStatus","Build status","Indicator")
        add("GeneratedCode","Generated Lua","Indicator")
        add("BuildVersion","Build revision","Text",nil,"0")
        add("PreviewVersion","Preview revision","Text",nil,"0")
    else
        local d = operation(props)
        for i,p in ipairs(d.ports) do add("In" .. i,p[1],"Text","Input") end
        add("NodeOut", d.kind == "statement" and "Statement" or "Result","Indicator","Output")
    end
    return controls, labels
end
function GetControls(props)
    if not isVisual(nodeRole(props)) then return legacy.controls(props) end
    local list = visualControls(props)
    return list
end
function GetControlLayout(props)
    local r = nodeRole(props)
    if not isVisual(r) then return legacy.layout(props) end
    local layout, graphics = {}, {}
    local _, labels = visualControls(props)
    for id, label in pairs(labels) do layout[id] = {Style="None",PrettyName=label} end
    local function label(value,x,y,w,h,size,color)
        graphics[#graphics+1] = {Type="Label",Text=value,Position={x,y},Size={w,h},FontSize=size,
            Color=color or colors.text,HTextAlign="Left",VTextAlign="Center",WordWrap=true}
    end
    local function widget(id,style,x,y,w,h,readOnly)
        local item = {Style=style,PrettyName=labels[id],Position={x,y},Size={w,h},FontSize=14,
            Color=colors.field,TextColor=colors.text,CornerRadius=4}
        if style=="Button" then item.Legend, item.ButtonStyle, item.ButtonVisualStyle=labels[id],"Trigger","Flat"
        else item.IsReadOnly = readOnly or false end
        layout[id] = item
        return item
    end
    local height = r == VISUAL and 250 or 380
    graphics[1] = {Type="GroupBox",Text="",Position={0,0},Size={620,height+24},Fill=colors.ink,StrokeWidth=0,ZOrder=-10}
    if r == VISUAL then
        local d = operation(props)
        label(GetPrettyName(props),20,12,580,42,23)
        label(d.help,20,60,580,60,15,colors.dim)
        for i, p in ipairs(d.ports) do label(p[1] .. "  ·  " .. p[2] .. (p[3] and " (optional)" or ""),
            20 + ((i-1)%2)*290,132+math.floor((i-1)/2)*34,280,30,14) end
        if #d.ports == 0 then
            label("In Design mode, edit this node in Properties and expose its output under Control Pins.",20,132,575,56,14,colors.dim)
        end
        label("Output  ·  " .. d.kind,20,207,575,28,14,colors.dim)
    else
        local extra = property(props,"page_index",1) == 2
        label(extra and "Preview panel" or "Build plugin",20,12,580,40,24)
        label("Plugin name",20,62,180,22,14,colors.dim)
        widget("PluginName","Text",20,88,578,40)
        if extra then
            label("Export a panel when the UCI controls change. Connect Preview script to its code input to test edits.",20,138,577,52,14)
            widget("GeneratePanel","Button",20,204,235,40)
        else
            widget("Validate","Button",20,144,166,40)
            widget("Preview","Button",196,144,165,40)
            widget("Generate","Button",371,144,227,40).Color=colors.active
        end
        local y = extra and 250 or 190
        widget("BuildStatus","Text",20,y,578,54,true)
        label("Generated Lua",20,y+57,500,23,14,colors.dim)
        widget("GeneratedCode","Text",20,y+82,578,extra and 36 or 81,true).FontSize=11
    end
    label(developerCredit,20,height,578,19,11,colors.dim)
    return layout,graphics
end
