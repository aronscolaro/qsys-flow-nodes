-- Each operation declares the pins and inspector properties used by both the schematic and compiler.
local categories, catalog, operations = {}, {}, {}
local function group(name)
    categories[#categories + 1] = name
    operations[name] = {}
    return function(nameOfNode, kind, ports, fields, help)
        catalog[nameOfNode] = { name = nameOfNode, group = name, kind = kind, ports = ports, fields = fields, help = help }
        table.insert(operations[name], nameOfNode)
    end
end

local fields = {
    ["Display ID"] = { "string", "Status" }, ["Message"] = { "string", "Ready" },
    ["Control ID"] = { "string", "Button" }, ["Caption"] = { "string", "" },
    ["Widget"] = { "enum", "Trigger button", { "Trigger button", "Toggle button", "Momentary button",
        "Fader", "Integer knob", "Text input", "Combo box", "List box", "Text display", "LED" } },
    ["Pin direction"] = { "enum", "Automatic", { "Automatic", "Both", "Input", "Output", "None" } },
    ["Minimum"] = { "double", 0 }, ["Maximum"] = { "double", 100 },
    ["Panel order"] = { "integer", 0, 0, 65535 },
    ["Control field"] = { "enum", "String", { "String", "Value", "Boolean", "Position", "Legend", "Choices",
        "Color", "IsDisabled", "IsInvisible", "IsIndeterminate" } },
    ["Text"] = { "string", "" }, ["Number literal"] = { "string", "1" },
    ["Boolean value"] = { "enum", "True", { "True", "False" } }, ["Bytes in hex"] = { "string", "0D 0A" },
    ["Identifier"] = { "string", "value" }, ["Member name"] = { "string", "Value" },
    ["Identifiers"] = { "string", "value" }, ["Parameters"] = { "string", "" },
    ["Function name"] = { "string", "handle" }, ["API name"] = { "string", "print" },
    ["API preset"] = { "enum", "Custom", { "Custom", "print", "require", "string.format", "table.insert", "Timer.New",
        "Timer.CallAfter", "Component.New", "TcpSocket.New", "UdpSocket.New", "HttpClient.Download", "HttpClient.Upload",
        "NamedControl.GetValue", "NamedControl.SetValue", "NamedControl.GetString", "NamedControl.SetString", "NamedControl.Trigger" } },
    ["Method name"] = { "string", "Start" }, ["Component name"] = { "string", "MyComponent" },
    ["Binary operator"] = { "enum", "+", { "+", "-", "*", "/", "//", "%", "^", "..", "==", "~=", "<", "<=",
        ">", ">=", "and", "or", "&", "|", "~", "<<", ">>" } },
    ["Unary operator"] = { "enum", "not", { "not", "-", "#", "~" } },
    ["Label name"] = { "string", "again" }
}
local q = group("Q-SYS")
q("UCI control", "control", {}, {"Control ID","Caption","Widget","Pin direction","Minimum","Maximum","Panel order"},
    "Adds a native control to the generated plugin. Wire it to an event, a reader, a writer or the builder's Interface pin.")
q("When control changes", "statement", {{"Control","value"},{"Do","statement"}}, {},
    "Runs Do when the control fires or changes. Use a Name node called control to access the callback argument.")
q("Read control", "value", {{"Control","value"}}, {"Control field"}, "Reads a property of a Q-SYS control.")
q("Set control", "statement", {{"Control","value"},{"Value","value"}}, {"Control field"}, "Writes a value to a Q-SYS control.")
q("After delay", "statement", {{"Seconds","value"},{"Do","statement"}}, {}, "Connect a Number or numeric expression to Seconds. Do runs once after that interval.")
q("Named component", "value", {}, {"Component name"}, "Gets a named component from the current design with Component.New.")

q("On button press", "statement", {{"Do","statement",true}}, {"Control ID","Caption","Panel order"},
    "Creates a UCI button. Its Do connection runs every time the button is pressed.")
q("Show message", "statement", {{"Text","value",true}}, {"Display ID","Caption","Message","Panel order"},
    "Creates a UCI readout. When this action runs, it shows Message or the value wired to Text.")

local v = group("Values")
v("Text", "value", {}, {"Text"}, "A literal string. The compiler quotes it for Lua.")
v("Number", "value", {}, {"Number literal"}, "A decimal or hexadecimal Lua number.")
v("Boolean", "value", {}, {"Boolean value"}, "A true or false value.")
v("Nil", "value", {}, {}, "The Lua nil value.")
v("Bytes", "value", {}, {"Bytes in hex"}, "A binary string. Enter byte pairs, such as 02 41 0D.")
v("Name", "reference", {}, {"Identifier"}, "Reads a variable or supplies the destination for an assignment.")
v("List", "list", {{"First","values"},{"Then","values"}}, {}, "Joins values in order. Chain List nodes for any number of items or assignment targets.")
v("Single result", "value", {{"Expression","value"}}, {}, "Keeps the first result from a function call or varargs.")

local mathNodes = group("Logic and math")
mathNodes("Binary operation", "value", {{"Left","value"},{"Right","value"}}, {"Binary operator"},
    "Combines two expressions with a Lua arithmetic, logical, comparison, concatenation or bitwise operator.")
mathNodes("Unary operation", "value", {{"Operand","value"}}, {"Unary operator"}, "Applies a Lua unary operator to one expression.")

local data = group("Variables and tables")
data("Local variables", "statement", {{"Initial values","values",true}}, {"Identifiers"}, "Declares one or more locals. Separate names with commas.")
data("Assign", "statement", {{"Targets","targets"},{"Values","values"}}, {}, "Assigns one or more values in parallel. Use Name, Member or Index for the targets.")
data("Member", "reference", {{"Object","value"}}, {"Member name"}, "Reads or addresses a named field on a table or native object.")
data("Index", "reference", {{"Object","value"},{"Key","value"}}, {}, "Reads or addresses a field using a computed key.")
data("Table", "value", {{"Entries","fields",true}}, {}, "Creates a table. Wire values, keyed entries or a chain of Table entries.")
data("Keyed entry", "entry", {{"Key","value"},{"Value","value"}}, {}, "Adds an explicit key and value to a table constructor.")
data("Table entries", "fields", {{"First","fields"},{"Then","fields"}}, {}, "Joins constructor entries in order. A final call or vararg can expand to multiple entries.")

local f = group("Functions")
f("Call API", "call", {{"Arguments","values",true}}, {"API preset","API name"}, "Choose a common API or enter a Lua or Q-SYS function name. Wire a List when it takes several arguments.")
f("Call function", "call", {{"Function","value"},{"Arguments","values",true}}, {}, "Calls a function obtained from another node, including a closure.")
f("Call method", "call", {{"Object","value"},{"Arguments","values",true}}, {"Method name"}, "Calls a method and supplies its receiver, as in socket:Write(data).")
f("Function value", "value", {{"Body","statement",true}}, {"Parameters"}, "Creates an anonymous function that can capture locals. Parameters may end in ...")
f("Local function", "statement", {{"Body","statement",true}}, {"Function name","Parameters"}, "Declares a local function, including recursive functions.")
f("Define function", "statement", {{"Body","statement",true}}, {"Function name","Parameters"}, "Defines a function by name, dotted path or method. Use it for Designer callbacks too.")
f("Return", "statement", {{"Results","values",true}}, {}, "Returns zero or more results from the enclosing function.")
f("Varargs", "value", {}, {}, "Expands ... in a variadic function or in the top-level chunk.")

local flow = group("Program flow")
flow("Sequence", "statement", {{"First","statement"},{"Then","statement"}}, {}, "Runs two statements in order. Chain Sequence nodes for longer programs.")
flow("If", "statement", {{"Condition","value"},{"Then","statement",true},{"Else","statement",true}}, {}, "Chooses a branch. Wire another If into Else for additional conditions.")
flow("While", "statement", {{"Condition","value"},{"Body","statement",true}}, {}, "Repeats while the condition is true.")
flow("Repeat until", "statement", {{"Body","statement",true},{"Condition","value"}}, {}, "Runs the body before testing the condition. Its locals are visible to the test.")
flow("For range", "statement", {{"From","value"},{"To","value"},{"Step","value",true},{"Body","statement",true}}, {"Identifier"}, "Iterates over a numeric range. Step defaults to one.")
flow("For each", "statement", {{"Iterator values","values"},{"Body","statement",true}}, {"Identifiers"}, "A generic for loop. For example, wire a call to pairs as the iterator.")
flow("Scope", "statement", {{"Body","statement",true}}, {}, "Creates a lexical do ... end scope for local declarations.")
flow("Break", "statement", {}, {}, "Exits the nearest enclosing loop.")
flow("Label", "statement", {}, {"Label name"}, "Marks a Lua jump target inside the current function.")
flow("Go to", "statement", {}, {"Label name"}, "Jumps to a visible label in the current function.")

local function fieldValue(node, key)
    local value = node.fields and node.fields[key]
    if value == nil then return fields[key][2] end
    return value
end

-- Reject only results whose type is known. Names, calls, member access and other
-- dynamic expressions can still return any Lua value, including native objects.
local literalTypes = {
    Text="string", Bytes="string", Number="number", Boolean="boolean", Nil="nil",
    ["UCI control"]="object", ["Named component"]="object", Table="object", ["Function value"]="function"
}
local controlInputs = {["When control changes"]=true, ["Read control"]=true, ["Set control"]=true}
local function connectionIssue(op, index, source)
    if index ~= 1 then return nil end
    local kind = literalTypes[source.op]
    if op == "After delay" then
        if kind and kind ~= "number" then
            return "Seconds needs a number. Connect Number or a numeric expression."
        elseif source.op == "Number" and (tonumber(fieldValue(source,"Number literal")) or 0) < 0 then
            return "Seconds must be zero or greater."
        end
    elseif controlInputs[op] and kind and kind ~= "object" then
        return "Control needs a UCI control or an expression that returns a control."
    end
end
