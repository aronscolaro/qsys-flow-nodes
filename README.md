# Flow Nodes for Q-SYS

![Flow Nodes 2.1.1](https://raw.githubusercontent.com/aronscolaro/qsys-flow-nodes/main/docs/badges/flow-nodes.svg) ![Room Status 1.0.1.1](https://raw.githubusercontent.com/aronscolaro/qsys-flow-nodes/main/docs/badges/room-status.svg) ![Q-SYS Designer 10.5.1 F6](https://raw.githubusercontent.com/aronscolaro/qsys-flow-nodes/main/docs/badges/designer.svg) [![License GPLv3](https://raw.githubusercontent.com/aronscolaro/qsys-flow-nodes/main/docs/badges/license.svg)](https://github.com/aronscolaro/qsys-flow-nodes/blob/main/LICENSE)

Build an editable Lua plugin by wiring controls, events and actions on the Q-SYS schematic. Start with **Visual Lua.qsys** to preview a working graph before exporting your own plugin.

[![Download Q-SYS ZIP](https://raw.githubusercontent.com/aronscolaro/qsys-flow-nodes/main/docs/badges/download.svg)](https://github.com/aronscolaro/qsys-flow-nodes/raw/refs/heads/main/downloads/qsys-flow-nodes.zip)　[SHA-256](https://github.com/aronscolaro/qsys-flow-nodes/blob/main/downloads/SHA256SUMS.txt)　·　**Developed by Aron Scolaro**　·　[aronscolaro.com](https://aronscolaro.com)

![Room Status UCI displaying Meeting in progress after the button press](https://raw.githubusercontent.com/aronscolaro/qsys-flow-nodes/main/docs/images/flow-nodes-02-preview.png)

In the Visual Lua example, **Run Preview** sends five nodes and two UCI controls to the preview panel. **Start meeting** updates the room status locally.

Install **Flow Nodes** to edit graphs. **Room Status** is an optional example that runs independently. The two starter designs use the 9.10.2 file format. Save a separate copy if you upgrade a design in 10.5.1.

Copy **Plugins/Flow Nodes.qplug** to the Designer plugins folder. To open the standalone example, also install **Plugins/Room Status.qplug**.

The compiler now defines `GetProperties()` for standalone and preview panels, even with no custom properties. Rebuild previously generated panels to include that fix. Generated visual plugins use the fourth version field for this compiler update, preserving the per-builder revision. Room Status is version 1.0.1.1. Its button updates the readout to **Meeting in progress**.

## Panels and properties

Captured in Q-SYS Designer 10.5.1 on Windows in local emulation (F6).

<details>
<summary>Flow Node and its properties</summary>

![Flow Node describing how to wire the button output](https://raw.githubusercontent.com/aronscolaro/qsys-flow-nodes/main/docs/images/flow-nodes-01-node.png)

![Visual Node properties for a UCI trigger button](https://raw.githubusercontent.com/aronscolaro/qsys-flow-nodes/main/docs/images/flow-nodes-properties.png)

</details>

<details>
<summary>Room Status · standalone example</summary>

![Standalone Room Status plugin showing the updated meeting text](https://raw.githubusercontent.com/aronscolaro/qsys-flow-nodes/main/docs/images/room-status-01-meeting.png)

![Room Status debug property](https://raw.githubusercontent.com/aronscolaro/qsys-flow-nodes/main/docs/images/room-status-properties.png)

</details>

<details>
<summary>Meeting Room · simulated display</summary>

![Meeting Room UCI with Wireless selected and feedback from the simulator](https://raw.githubusercontent.com/aronscolaro/qsys-flow-nodes/main/docs/images/flow-nodes-03-meeting.png)

</details>

## Try it in two minutes

1. Extract the Q-SYS ZIP linked above on your Windows Designer machine. Copy **Plugins/Flow Nodes.qplug** to **Documents\QSC\Q-Sys Designer\Plugins**. Open **Visual Lua.qsys**. It contains a small working graph, a preview component and a UCI with both controls already placed.
2. Press **F6** to emulate. Click **Run Preview** on the schematic. Open **User Control Interfaces → Room Status → Controls** and press **Start meeting**. The readout displays **Meeting in progress**.
3. Return to Design mode. Select the **Text** node and change its **Text** property to **Room is booked**. Emulate again, click **Run Preview**, and press **Start meeting** to see the new message.
4. To export your changes, double-click **Build Plugin** in emulation and click **Generate Plugin**. The initial example is also included as **Room Status.qplug**. You can install that file on its own.

Edit nodes and wires in Design mode. Use Emulate or Run for checking, previewing and exporting. The two starter files use the Designer 9.10.2 file format. [Designer emulation](https://help.qsys.com/Content/Q-Sys_Designer/003_Emulate_Mode.htm) · [Installing a plugin](https://help.qsys.com/DeveloperHelp/Content/Getting_Started/Building_a_Plugin.htm)

## Build a new graph

### Build and test on a Mac

The [separate Mac release](https://github.com/aronscolaro/qsys-flow-nodes/releases/latest) includes the standalone editor. The Q-SYS ZIP above targets Designer on Windows.

![The Room Status graph running in the Mac editor, with its UCI controls and Lua events](https://raw.githubusercontent.com/aronscolaro/qsys-flow-nodes/main/mac-preview/Flow%20Nodes%20on%20Mac.png)

Open **Flow Nodes Preview.app** from the Mac release ZIP. The editor runs the generated Lua locally and restores your last draft on startup. The download also includes **Delayed Room Status.flownodes**, a working two-second timer example.

1. Choose **New** to start with an empty canvas. Add **On button press** and **Show message** from the library.
2. Click **Do** on the button node, then **Run** on the message node. Dragging between those pins also connects them.
3. Select **Show message** and enter your text in **Inspector → Message**. Click **▶ Run** in the toolbar and press **Start** in **UCI preview**. The readout displays your message and the event log records the callback.
4. To add a delay, insert **After delay** between the two nodes and connect a **Number** to **Seconds**. Click an item under **Graph issues** to locate an incomplete or incompatible connection.
5. Use **Save** to keep an editable `.flownodes` file. **Export .qplug** builds a standalone Q-SYS plugin with its UCI controls. The Mac host simulates controls and timers. Test device and network APIs in Designer or on a Core.

### Build on the Q-SYS schematic

Place **Flow Nodes → Flow Node** from the schematic library. Its default **Node Type** is **Visual Node**. Pick a **Category**, then an operation. The inspector shows that operation's settings. Open the node to see what each input accepts. You can also copy a configured node with its pins exposed from the starter.

Expose the required **Control Pins** in Properties. Connect a node's **Result** or **Statement** output to a named input on the operation that uses it. To create the builder, place another Flow Node and change **Node Type** to **Build Plugin**. Double-click it in emulation to check the graph, run a preview or generate a plugin.

The sample has five operation nodes. Each row below represents a wire in the supplied schematic.

| From | To |
| --- | --- |
| UCI control · StartMeeting | When control changes → Control |
| UCI control · RoomStatus | Set control → Control |
| Text · Meeting in progress | Set control → Value |
| Set control → Statement | When control changes → Do |
| When control changes → Statement | Build Plugin → Program |

Use **Sequence** to run multiple statements in order. Wire **First** and **Then** and send the combined statement into an event, function or the builder. To reuse a computed result, assign it to a local and use **Name** wherever you need it. A shared expression wire evaluates the expression each time the generated Lua reaches it.

### Builder inputs

| Pin | Connect |
| --- | --- |
| **Program** | Statements to execute when the exported plugin starts. Event nodes install callbacks here. |
| **Interface** | Additional UCI controls, joined with **List**. A control used elsewhere in the graph is already included. A controls-only plugin can use this input by itself. |
| **Shared** | Helpers and local declarations used by both stages. Their lexical scope includes the Designer and Program statements. |
| **Designer** | Design-time declarations such as **Define function** for `GetProperties`, `GetComponents`, `GetPins`, or `GetWiring`. |

The generated component has its own **UCI** tab and code. In a new project, select its widgets in Design mode and drag or copy them onto your UCI page. The starter already links its button and readout to its preview panel. Keep the **Control ID** stable when changing a caption or wiring an existing UCI. Set **Panel order** to control placement on the generated tab. [Q-SYS UCI customization](https://help.qsys.com/Content/Schematic_Library/uci_customization.htm)

## Visual Lua vocabulary

| Category | What you can express |
| --- | --- |
| **Q-SYS** | Declare UCI controls, respond to events, read and write control properties, schedule delays and get named components. For a list or combo box, assign a table of options with **Set control → Choices**. |
| **Values** | Strings, binary strings, numbers, booleans, nil, variable names, ordered lists of values, and forcing a single return value. |
| **Logic and math** | Lua 5.3 arithmetic, comparison, logical, concatenation and bitwise operators. The `and` and `or` nodes short-circuit. |
| **Variables and tables** | Local declarations, parallel assignment, table constructors, keyed entries, field access and computed indexes. |
| **Functions** | Named and anonymous functions, closures, recursion, methods, arbitrary function calls, varargs and multiple return values. |
| **Program flow** | Sequencing, conditional branches, lexical scopes, numeric and generic loops, while, repeat, break, labels and goto. |

**Call API** includes a picker for common functions. Select **Custom** to enter any callable Lua or Q-SYS function by its dotted name. For example, **Timer.New** creates a timer. **Call method** can invoke its **Start** method. For callbacks, wire a **Function value** into the handler field of a table or object. Use **Member** and **Index** to reach properties beyond the convenience picker. Choose **List** for function arguments and **Table entries** for table constructors.

A **Define function** node on the Designer input can implement a native plugin hook. The builder supplies default control definitions and a layout. To extend one of these hooks, capture the original function in a shared or Designer local before defining the replacement, then call it and extend its result. Use the Q-SYS documentation for the arguments, permissions and runtime availability of individual APIs. [Q-SYS plugin hooks](https://help.qsys.com/DeveloperHelp/Content/Standards_Definitions/Reserved_Functions.htm) · [Q-SYS Lua environment](https://help.qsys.com/DeveloperHelp/Content/Getting_Started/Q-SYS_Core_OS_Environment_Overview.htm) · [Lua 5.3 language](https://www.lua.org/manual/5.3/manual.html#9)

## Preview and export

- **Check Graph** reads the connected nodes and validates pin types, required wires, control IDs and identifiers. A loop in the program uses a loop node. An accidental circular wire is reported on the builder. On hosts exposing the Lua compiler, it also checks the generated chunk's syntax.
- **Run Preview** sends the compiled runtime to the **Preview script** output. The starter connects it to the preview component's **code** input. Each click reloads the script and reinitializes its Lua state.
- For a custom preview panel or a change to control definitions, click **Preview panel → Export Preview Panel**. Install the file, put **Flow Nodes → Preview → your plugin** in the schematic, enable **Show Debug**, and wire **Preview script** to its **code** pin. Drag the preview panel's widgets onto your test UCI. Logic-only edits reuse that panel. [Q-SYS code-pin debugging](https://help.qsys.com/DeveloperHelp/Content/Getting_Started/Building_a_Plugin.htm)
- **Generate Plugin** creates a normal plugin with its UCI and runtime. Install it on the Designer workstation and select **Flow Nodes → Generated → your plugin**. The deployed plugin runs independently of the authoring graph.
- **Build status** shows the exported file under **media/Flow Nodes/**. On a Core, retrieve it from **Core Manager → Files**. **Generated Lua** also contains the complete file, including when media storage is unavailable. Save it as UTF-8 with the **.qplug** extension. [Q-SYS file locations](https://help.qsys.com/Content/Control_Scripting/Using_Lua_in_Q-Sys/Directory.htm)

The plugin name determines its stable ID. Builds increment the revision on that builder. Use a different name for an independent plugin. A preview panel has a separate ID and revision. Source expansion from large repeated expressions is checked before duplicating a fragment over 1 MiB. Use a named local for a shared value or a function for repeated logic.

## Existing Meeting Room selector

1. Unzip **Flow Nodes.zip**. Open **Flow Nodes.qplug** on the Windows PC with Q-SYS Designer to install the component. Open **Meeting Room.qsys**. The starter uses the Designer 9.10.2 file format.
2. Press **F6 / Emulate**. Open **User Control Interfaces → Meeting Room**. Tap **Wireless**. The display simulator reports **HDMI 2**, then **Wireless** lights up.
3. Open **UCI Selector → Sources**. In the third row, enter **Document Camera** and **HDMI 3**. Its button appears in the Meeting Room UCI. A blank label and input leave that position hidden. The template has eight linked positions.
4. Open **Display**. Change **Simulated input** to **HDMI 1** to simulate a selection made with the display remote. Enable **Ignore commands** and select another source to see the confirmation timeout.
5. Save in emulation to keep your edited labels and values in the design. [Q-SYS Emulate Mode](https://help.qsys.com/Content/Q-Sys_Designer/003_Emulate_Mode.htm)

### Use a real display

In Design mode select the **Display** node and set **Display Connection**.

| Connection | Setup |
| --- | --- |
| **Control Pins** | Wire **Device → Select input** to the device driver's string input and the driver's actual source output to **Device → Reported input**. Drivers with separate command and feedback strobes can also use **Send trigger** and **Report trigger**. A report strobe confirms a repeated value. |
| **TCP Lines** | Enter the display address, port, line ending, select command, status query and reply format from its protocol manual. A single literal **{input}** marks the value in the select command and in the reply. The runtime reads complete lines and requests status again on reconnection. An empty query selects unsolicited-feedback operation. |
| **Simulator** | Runs a local display model. This is the mode selected in the included project. |

The TCP property defaults illustrate the syntax. For example, **INPUT {input}** with value **HDMI 2** sends **INPUT HDMI 2**, the **INPUT?** query requests feedback, and **INPUT={input}** accepts **INPUT=HDMI 2**. Configure these strings for your model. TCP Lines supports one text command per line and a persistent connection. Equipment using binary packets or a login exchange can use its Q-SYS driver through Control Pins.

### Export the selector

Open **UCI Selector → Build**, enter a name and click **Generate Plugin** in Emulate or Run mode. The selector requests the configuration of the Display wired to it. Both flow connections must be present. The output includes the source labels and values, timeout, transport settings and the runtime. The generated component has its own UCI and Display tabs, with the same eight UCI control IDs.

The Build page displays the file path under **media/Flow Nodes/**. When running on a Core, retrieve the file in **Core Manager → Files**. If the runtime cannot write the media folder, copy **Generated Lua** into a UTF-8 text file with the **.qplug** extension. Open the file in Designer and select **Flow Nodes → Generated**. A repeated export with the same name preserves the plugin ID and increments its revision in this selector. Use a different name to create an independent plugin. [Q-SYS plugin installation](https://help.qsys.com/DeveloperHelp/Content/Getting_Started/Building_a_Plugin.htm)

### Add a selector to a schematic

Place **Flow Nodes → Flow Node** twice. Set **Node Type** to **UCI Selector** on the first instance and **Display** on the second. Expose the **Flow** pins in Properties and wire both directions.

| From | To |
| --- | --- |
| UCI Selector · Command | Display · Command |
| Display · Active Input | UCI Selector · Active Input |

The Flow pins carry the node protocol. The Device pins carry the display driver's plain input value. The selector workflow exports one wired selector/display pair.

For a custom UCI, open the selector's **UCI** tab in Design mode. Select the source buttons and readouts you need, then drag or paste them onto the page together. Copy all eight buttons once to reserve future positions. Runtime labels, feedback and visibility follow the selector. The supplied **Meeting Room** page already contains these links. [Q-SYS UCI controls](https://help.qsys.com/Content/Schematic_Library/uci_customization.htm)

## Verification and maintenance

Build from source with Python 3 and Lua 5.3. Set `LUA` to the interpreter path if it is not on PATH. Run `python3 build.py` to regenerate the editor, standalone example, native design snapshots and ZIP. The installed plugin needs no build tools.

Run the following from the package directory.

- `lua5.3 tests/visual.lua` exercises the grammar, operators, closures, loops, table and return semantics, host calls, UCI types, diagnostics, and both generated plugin variants.
- `lua5.3 tests/native-graph.lua` exercises native graph discovery against a simulated notification bus, retry, simultaneous builders, validation, preview and file export.
- `lua5.3 tests/flow.lua` exercises the Meeting Room selector, simulator, native pins, TCP handling and its standalone export. This test uses dkjson on the Lua package path.
- `python3 tests/starter.py` checks the ZIP and both native schematics with the independent `nrbf==0.1.2` reader, including wire endpoints, source fingerprints and UCI links.
- On a Mac with Xcode Command Line Tools, run `mac-preview/script/build_and_run.sh --package` to build the local app and ZIP with Lua 5.3.6. With dkjson on the Lua package path, run `lua5.3 tests/mac-studio.lua "mac-preview/dist/Flow Nodes Preview.app/Contents/Resources"` to exercise the bundled compiler, timers, UCI controls and exported Lua.

These checks run locally in Lua 5.3 and inspect the native project files. Both starter designs were checked in Designer 10.5.1. Commissioning on a Core remains a separate step.

## License

Developed by Aron Scolaro · [GPLv3](https://github.com/aronscolaro/qsys-flow-nodes/blob/main/LICENSE).
