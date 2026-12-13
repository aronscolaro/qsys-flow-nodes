-- Compile connected visual syntax directly to a standalone Lua chunk.
local keywords = {}
for word in ("and break do else elseif end false for function goto if in local nil not or repeat return then true until while"):gmatch("%S+") do
    keywords[word] = true
end
local function trimVisual(s) return tostring(s or ""):match("^%s*(.-)%s*$") end
local function fail(message) error(message, 0) end
local function identifier(value, where)
    local s = trimVisual(value)
    if not s:match("^[A-Za-z_][A-Za-z0-9_]*$") or keywords[s] then
        fail(where .. " needs a Lua identifier. Received " .. string.format("%q", s) .. ".")
    end
    return s
end
local function qualified(value, where, allowMethod)
    local s, path, hasMethod = trimVisual(value), {}, false
    for piece, separator in (s .. "."):gmatch("([^.:]*)([.:])") do
        if hasMethod and separator == ":" then fail(where .. " has an invalid method name.") end
        path[#path+1] = identifier(piece, where) .. separator
        if separator == ":" then hasMethod = true end
    end
    local result = table.concat(path):sub(1, -2)
    if result ~= s or s == "" or (hasMethod and (not allowMethod or not s:match(":[^.]+$"))) then
        fail(where .. " needs a dotted function name" .. (allowMethod and " or a method name." or "."))
    end
    return result
end
local function names(value, where, parameters)
    local result, variadic = {}, false
    if parameters and trimVisual(value) == "" then return "", false end
    for part in (tostring(value) .. ","):gmatch("([^,]*),") do
        local name = trimVisual(part)
        if variadic then fail(where .. " requires ... to be the last parameter.") end
        if parameters and name == "..." then variadic = true else name = identifier(name, where) end
        result[#result+1] = name
    end
    return table.concat(result, ", "), variadic
end
local widgetKinds = {
    ["Trigger button"] = {"Button","Trigger"}, ["Toggle button"] = {"Button","Toggle"},
    ["Momentary button"] = {"Button","Momentary"}, ["Fader"] = {"Fader",""},
    ["Integer knob"] = {"Knob",""}, ["Text input"] = {"Text","input"},
    ["Combo box"] = {"ComboBox","input"}, ["List box"] = {"ListBox","input"},
    ["Text display"] = {"Text","Text"}, ["LED"] = {"Led","Led"}
}
local function isValue(kind)
    return kind == "value" or kind == "reference" or kind == "call" or kind == "control"
end
local function accepts(want, kind)
    if want == "statement" then return kind == "statement" or kind == "call" end
    if want == "targets" then return kind == "list" or kind == "reference" or kind == "control" end
    if want == "fields" then return isValue(kind) or kind == "fields" or kind == "entry" end
    if want == "interface" then return kind == "control" or kind == "list" end
    return isValue(kind) or (want == "values" and kind == "list")
end
local function indent(code)
    if code == "" then return "" end
    return "    " .. code:gsub("\n", "\n    ") .. "\n"
end
local function section(head, body, tail) return head .. "\n" .. indent(body) .. (tail or "end") end
local function quoted(value)
    -- Keep every literal on one physical line, including after pretty-print indentation.
    return string.format("%q", value):gsub("\\\n", "\\n")
end
local function enumValue(node, key)
    local value = fieldValue(node, key)
    for _, v in ipairs(fields[key][3]) do if v == value then return value end end
    fail(node.op .. " has an unknown " .. key .. ".")
end

local function compileVisual(graph, roots, rawTitle, revision, previewPanel, checkpoint)
    local title = trimVisual(rawTitle)
    if title == "" or title:find("[%c~]") then fail("Enter a plugin name without control characters or ~.") end
    local active, visited, widgets, owners = {}, {}, {}, {}
    local visitedCount, ticks = 0, 0
    local uses, queue, cache = {}, {}, {}
    local function tick()
        ticks = ticks + 1
        if checkpoint and ticks % 32 == 0 then checkpoint() end
    end
    local function reference(id)
        if not id or id == "" then return end
        if not uses[id] then queue[#queue+1] = id end
        uses[id] = (uses[id] or 0) + 1
    end
    for _, id in pairs(roots) do reference(id) end
    while #queue > 0 do
        local node = graph[table.remove(queue)]
        if node then for _, id in pairs(node.inputs or {}) do reference(id) end end
        tick()
    end
    local function register(key, n, widgetType, idField)
        local id = trimVisual(fieldValue(n,idField or "Control ID"))
        if id == "" or id:find("%c") then fail("UCI control needs a stable Control ID.") end
        if owners[id] and owners[id] ~= key then fail("Two UCI control nodes use ID '" .. id .. "'. Give each a different ID or wire the same node twice.") end
        if not owners[id] then
            local label = trimVisual(fieldValue(n,"Caption"))
            local w = widgetKinds[widgetType or enumValue(n,"Widget")]
            local pin = enumValue(n,"Pin direction")
            local lo, hi = tonumber(fieldValue(n,"Minimum")), tonumber(fieldValue(n,"Maximum"))
            if w[1] == "Fader" or w[1] == "Knob" then
                if not lo or not hi or not (lo < hi) or math.abs(lo) == math.huge or math.abs(hi) == math.huge then
                    fail("UCI control '" .. id .. "' needs Minimum below Maximum.")
                end
                local bound = w[1] == "Knob" and 999999999 or 1000000000
                if lo < -bound or hi > bound then fail("Range exceeds the Q-SYS control limits for '" .. id .. "'.") end
                if w[1] == "Knob" and (lo%1 ~= 0 or hi%1 ~= 0) then fail("Integer knob bounds must be whole numbers.") end
            end
            if pin == "Automatic" then pin = (w[2] == "Text" or w[1] == "Led") and "Output" or "Both" end
            owners[id] = key
            widgets[#widgets+1] = {id=id, label=label ~= "" and label or id, style=w[1], subtype=w[2],
                pin=pin, min=lo, max=hi, order=tonumber(fieldValue(n,"Panel order")) or 0}
        end
        return "Controls[" .. quoted(id) .. "]"
    end

    local emit
    emit = function(key, want, ctx, inlet)
        local n = graph[key]
        if not n then fail(inlet .. " has no responding node. Check its wire and run in Emulate or Run mode.") end
        local op, d = n.op, catalog[n.op]
        if not d then fail(inlet .. " received an unknown node.") end
        if active[key] then fail("Wire cycle at " .. op .. " → " .. inlet .. ". Use a loop node for repetition.") end
        if not accepts(want, d.kind) then fail(inlet .. " expects " .. want .. " but received " .. op .. " (" .. d.kind .. ").") end
        tick()
        local shape = want .. (ctx.loop and "/loop" or "") .. (ctx.vararg and "/vararg" or "")
        if cache[key] and cache[key][shape] then
            local expanded = cache[key][shape]
            if #expanded > 1024 * 1024 then
                fail(op .. " repeats over 1 MiB of generated Lua at " .. inlet .. ". Store the result in a local or call a function.")
            end
            return expanded
        end
        if not visited[key] then visited[key], visitedCount = true, visitedCount + 1 end
        active[key] = true
        local function f(name) return fieldValue(n, name) end
        local function arg(i, expect, inner)
            local p, source = d.ports[i], (n.inputs or {})["In" .. i]
            if not source or source == "" then
                if p[3] then return "" end
                fail(op .. " → " .. p[1] .. " needs a wire (" .. (expect or p[2]) .. ").")
            end
            local problem = graph[source] and connectionIssue(op,i,graph[source])
            if problem then fail(op .. " → " .. problem) end
            return emit(source, expect or p[2], inner or ctx, op .. " → " .. p[1])
        end
        local function fn(head, variadic) return section(head, arg(1, nil, {vararg=variadic, loop=false})) end
        local loop = {vararg=ctx.vararg, loop=true}
        local code
        if op == "UCI control" then code = register(key,n)
        elseif op == "On button press" then
            local button = register(key,n,"Trigger button")
            code = section("(" .. button .. ").EventHandler = function(control)", arg(1,nil,{vararg=false,loop=false}))
        elseif op == "Show message" then
            local display, value = register(key,n,"Text display","Display ID"), arg(1)
            code = "(" .. display .. ").String = " .. (value == "" and quoted(f("Message")) or "tostring(" .. value .. ")")
        elseif op == "Text" then code = quoted(f("Text"))
        elseif op == "Bytes" then
            local hex = f("Bytes in hex"):gsub("%s+","")
            if #hex%2 ~= 0 or hex:find("[^%x]") then fail("Bytes needs complete hexadecimal pairs.") end
            code = '"' .. hex:gsub("%x%x", function(pair) return "\\x" .. pair end) .. '"'
        elseif op == "Number" then
            local literal = trimVisual(f("Number literal"))
            if not tonumber(literal) or literal:find("[^%xXxPp.+%-]") then fail("Number needs a Lua numeric literal.") end
            local sign = literal:sub(1,1)
            if sign == "+" then literal = literal:sub(2) elseif sign == "-" then literal = "(" .. literal .. ")" end
            code = literal
        elseif op == "Boolean" then code = enumValue(n,"Boolean value") == "True" and "true" or "false"
        elseif op == "Nil" then code = "nil"
        elseif op == "Name" then code = identifier(f("Identifier"), op)
        elseif op == "Varargs" then
            if not ctx.vararg then fail("Varargs needs a function whose Parameters end in ...") end
            code = "..."
        elseif op == "Single result" then code = "(" .. arg(1) .. ")"
        elseif op == "List" then code = arg(1,want) .. ", " .. arg(2,want)
        elseif op == "Binary operation" then code = "(" .. arg(1) .. " " .. enumValue(n,"Binary operator") .. " " .. arg(2) .. ")"
        elseif op == "Unary operation" then code = "(" .. enumValue(n,"Unary operator") .. " " .. arg(1) .. ")"
        elseif op == "Member" then code = "(" .. arg(1) .. ")." .. identifier(f("Member name"),op)
        elseif op == "Index" then code = "(" .. arg(1) .. ")[" .. arg(2) .. "]"
        elseif op == "Table" then code = "{" .. arg(1) .. "}"
        elseif op == "Keyed entry" then code = "[" .. arg(1) .. "] = " .. arg(2)
        elseif op == "Table entries" then code = arg(1) .. ", " .. arg(2)
        elseif op == "Call API" then
            local preset = enumValue(n,"API preset")
            local path = preset == "Custom" and qualified(f("API name"),op,false) or preset
            code = path .. "(" .. arg(1) .. ")"
        elseif op == "Call function" then code = "(" .. arg(1) .. ")(" .. arg(2) .. ")"
        elseif op == "Call method" then code = "(" .. arg(1) .. "):" .. identifier(f("Method name"),op) .. "(" .. arg(2) .. ")"
        elseif op == "Named component" then code = "Component.New(" .. quoted(f("Component name")) .. ")"
        elseif op == "Read control" then code = "(" .. arg(1) .. ")." .. enumValue(n,"Control field")
        elseif op == "Set control" then code = "(" .. arg(1) .. ")." .. enumValue(n,"Control field") .. " = " .. arg(2)
        elseif op == "When control changes" then
            code = section("(" .. arg(1) .. ").EventHandler = function(control)", arg(2,nil,{vararg=false,loop=false}))
        elseif op == "After delay" then
            code = section("Timer.CallAfter(function()", arg(2,nil,{vararg=false,loop=false}), "end, " .. arg(1) .. ")")
        elseif op == "Local variables" then
            local rhs = arg(1)
            code = "local " .. names(f("Identifiers"),op,false) .. (rhs == "" and "" or " = " .. rhs)
        elseif op == "Assign" then code = arg(1) .. " = " .. arg(2)
        elseif op == "Function value" or op == "Local function" or op == "Define function" then
            local params, variadic = names(f("Parameters"),op,true)
            local head = "function"
            if op == "Local function" then head = "local function " .. identifier(f("Function name"),op)
            elseif op == "Define function" then head = "function " .. qualified(f("Function name"),op,true) end
            code = fn(head .. "(" .. params .. ")", variadic)
        elseif op == "Return" then code = "do return " .. arg(1) .. " end"
        elseif op == "Sequence" then code = arg(1) .. ";\n" .. arg(2)
        elseif op == "Scope" then code = section("do", arg(1))
        elseif op == "If" then
            local condition, yes, no = arg(1), arg(2), arg(3)
            code = section("if " .. condition .. " then", yes, no == "" and "end" or section("else",no))
        elseif op == "While" then code = section("while " .. arg(1) .. " do", arg(2,nil,loop))
        elseif op == "Repeat until" then code = section("repeat", arg(1,nil,loop), "until " .. arg(2))
        elseif op == "For range" then
            local step = arg(3)
            code = section("for " .. identifier(f("Identifier"),op) .. " = " .. arg(1) .. ", " .. arg(2)
                .. (step == "" and "" or ", " .. step) .. " do", arg(4,nil,loop))
        elseif op == "For each" then code = section("for " .. names(f("Identifiers"),op,false) .. " in " .. arg(1) .. " do",arg(2,nil,loop))
        elseif op == "Break" then
            if not ctx.loop then fail("Break needs an enclosing loop in the same function.") end
            code = "break"
        elseif op == "Label" then code = "::" .. identifier(f("Label name"),op) .. "::"
        elseif op == "Go to" then code = "goto " .. identifier(f("Label name"),op)
        else fail("Unknown operation: " .. op) end
        active[key] = nil
        if uses[key] > 1 then
            cache[key] = cache[key] or {}
            cache[key][shape] = code
        end
        return code
    end
    local function root(pin, kind)
        local key = roots[pin]
        if not key or key == "" then return "" end
        return emit(key, kind, {loop=false, vararg=true}, "Build Plugin → " .. pin)
    end
    if not (roots.Program or roots.Designer or roots.Shared or roots.Interface) then
        fail("Wire a statement to Program, or connect Interface, Shared or Designer.")
    end
    local program, design, shared = root("Program","statement"), root("Designer","statement"), root("Shared","statement")
    root("Interface","interface")
    if visitedCount == 0 then fail("Connect a node to Build Plugin before building.") end
    table.sort(widgets,function(a,b) return a.order < b.order or (a.order == b.order and a.id < b.id) end)
    local version = "1.0." .. tostring(revision) .. ".1"
    local info = {Name="Flow Nodes~Generated~" .. title, Id=pluginId("visual/" .. title), Version=version,
        BuildVersion=version, Author=developerCredit, Description=title}
    if previewPanel then
        if owners.code then fail("The preview panel uses the control ID 'code'. Choose a different ID for that widget.") end
        info.Name, info.Id = "Flow Nodes~Preview~" .. title, pluginId("preview/" .. title)
    end
    local code = "-- Generated by Flow Nodes.\n-- SPDX-License-Identifier: GPL-3.0-only\nPluginInfo = " .. luaLiteral(info) .. "\n"
        .. "do\nlocal title = " .. quoted(title) .. "\nlocal widgets = " .. luaLiteral(widgets) .. "\n" .. generatedUI .. "\nend\n"
    local common = shared ~= "" and shared .. ";\n" or ""
    local live = common .. program .. "\n"
    if previewPanel then
        code = code .. section("if not Controls then", common .. design .. ";\n" .. previewAdapter) .. "\n"
    else
        code = code .. common
        if design ~= "" then code = code .. section("if not Controls then",design) .. "\n" end
        if program ~= "" then code = code .. section("if Controls then",program) .. "\n" end
    end
    if type(load) == "function" then
        local fn, err = load(code,"@visual-plugin","t",{})
        if not fn then fail("Lua syntax: " .. tostring(err)) end
    end
    return code, visitedCount, #widgets, live
end
