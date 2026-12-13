"""Inspect the packaged native project as data. Test dependency: nrbf==0.1.2."""
from hashlib import md5
from pathlib import Path
from zipfile import ZipFile
import gzip

from nrbf import NRBFParser

root = Path(__file__).resolve().parents[1]
with ZipFile(root / "Flow Nodes.zip") as archive:
    assert archive.testzip() is None
    assert set(archive.namelist()) == {"Flow Nodes.qplug", "Room Status.qplug", "Visual Lua.qsys", "Meeting Room.qsys", "README.md", "LICENSE"}
    for name in archive.namelist():
        assert archive.read(name) == (root / name).read_bytes()

source = (root / "Flow Nodes.qplug").read_bytes()
def document_for(name):
    binary = (root / name).read_bytes()
    boundary = binary.index(b"\x1f\x8b\x08")
    raw = gzip.decompress(binary[boundary:])
    parser = NRBFParser(raw)
    # Preserve back-references so the endpoints and UCI links can be checked by identity.
    parser._resolve = lambda item: item
    return parser, parser.parse(), raw


parser, document, raw = document_for("Meeting Room.qsys")


def deref(value):
    while isinstance(value, dict) and "__ref__" in value:
        value = parser.objects[value["__ref__"]]
    return value


def items(collection):
    collection = deref(collection)
    if isinstance(collection, list):
        return [deref(v) for v in collection]
    if "items" in collection:
        return items(collection["items"])
    return items(collection["_items"])[:collection["_size"]]


def propmap(component):
    return {deref(p["CodeName"]): deref(p["Value"]) for p in items(component["_Properties"])}


assert document["__class__"] == "QSC.QSys.Design.Document"
canvas, = items(document["_Pages"])
assert deref(canvas["_Title"]) == "Video Source Selection"
on_canvas = items(deref(canvas["_CurrentLayer"])["_Children"])
nodes = {deref(n["_CodeName"]): n for n in on_canvas if n["__class__"] == "QSC.QSys.Design.Component"}
assert set(nodes) == {"FlowSelector", "FlowDisplay"}
fp = "%PLUGIN%_9619fc34-da74-48a2-a998-19a1c2ce682c_%FP%_" + md5(source).hexdigest()
for node in nodes.values():
    assert deref(node["_FPClassName"]) == fp
    assert propmap(node)["plugin_source"].encode() == source
assert propmap(nodes["FlowSelector"])["Node Type"] == "UCI Selector"
assert propmap(nodes["FlowDisplay"])["Node Type"] == "Display"
assert propmap(nodes["FlowDisplay"])["Display Connection"] == "Simulator"
def wires_for(canvas_items):
    wires = set()
    for component in canvas_items:
        if component["__class__"] == "QSC.QSys.Design.Wire":
            ends = []
            for k, direction in (("_PinA", 2), ("_PinB", 1)):
                pin = deref(component[k])
                assert deref(pin["Direction"])["value__"] == direction
                owner = deref(pin["Provider"])
                assert pin in items(owner["PinProvider+_Pins"])
                assert component in items(pin["_Wires"])
                ends.append((deref(owner["_CodeName"]), deref(pin["CodeName"])))
            wires.add(tuple(ends))
    return wires


assert wires_for(on_canvas) == {
    (("FlowSelector", "Command"), ("FlowDisplay", "Command")),
    (("FlowDisplay", "ActiveInput"), ("FlowSelector", "ActiveInput")),
}

panel, = items(document["_WebPanels"])
# The native Designer resolves the style as the UCI is attached, even for <NONE>.
default_style, = items(document["_Styles"])
assert deref(default_style["_Name"]) == "<NONE>"
assert deref(deref(panel["_Style"])["_Link"]) is default_style
page, = items(panel["_Pages"])
layer, = items(page["_Layers"])
assert not layer["_IsHidden"]
for widget in items(layer["_Children"]) + on_canvas:
    if widget["__class__"] == "QSC.QSys.Design.ControlStyle" and deref(widget["_VisualStyle"])["value__"] == 4:
        assert widget["_TextColor"] in (0xff183442, 0xff23333e) and widget["_Color"] in (0xffeff3f6, 0xfff3f8f9)
assert deref(panel["_Title"]) == "Meeting Room"
assert deref(page["_Title"]) == "Video Source"
controls = {}
for widget in items(layer["_Children"]):
    if widget["__class__"] != "QSC.QSys.Design.ControlStyle":
        continue
    value = deref(deref(widget["_Value"])["_Link"])
    assert deref(value["_Id"]) is deref(nodes["FlowSelector"]["_Id"])
    assert deref(value["_OriginClassName"]) == fp
    controls[deref(value["_Name"])] = widget
assert set(controls) == {f"Source{i}" for i in range(1, 9)} | {"CurrentSource", "SelectionStatus"}
for i in range(1, 9):
    assert deref(controls[f"Source{i}"]["_VisualStyle"])["value__"] == 3
assert b"source placeholder" not in raw
print("PASS: ZIP, embedded code, two native nodes, both wires, eight linked UCI buttons and two readouts")

parser, document, raw = document_for("Visual Lua.qsys")
canvas, = items(document["_Pages"])
assert deref(canvas["_Title"]) == "Room Status"
on_canvas = items(deref(canvas["_CurrentLayer"])["_Children"])
nodes = {deref(n["_CodeName"]): n for n in on_canvas if n["__class__"] == "QSC.QSys.Design.Component"}
assert set(nodes) == {"Start", "Status", "Message", "SetStatus", "WhenPressed", "BuildPlugin", "PreviewPanel"}
configs = {name: propmap(node) for name,node in nodes.items()}
for name,node in nodes.items():
    code = configs[name]["plugin_source"].encode()
    expected_fp = deref(node["_ClassName"]) + "_%FP%_" + md5(code).hexdigest()
    assert deref(node["_FPClassName"]) == expected_fp
    if name != "PreviewPanel":
        assert code == source and expected_fp == fp
    else:
        assert b"Flow Nodes~Preview~Room Status" in code and b'Name="code"' in code
        assert expected_fp != fp and configs[name]["plugin_show_debug"]
expected_ops = {"Start":"UCI control", "Status":"UCI control", "Message":"Text",
                "SetStatus":"Set control", "WhenPressed":"When control changes"}
for name, op in expected_ops.items():
    p = configs[name]
    assert p["Node Type"] == "Visual Node" and p[p["Category"] + " node"] == op
assert configs["Message"]["Text"] == "Meeting in progress"
assert configs["Start"]["Control ID"] == "StartMeeting" and configs["Start"]["Widget"] == "Trigger button"
assert configs["Status"]["Control ID"] == "RoomStatus" and configs["Status"]["Widget"] == "Text display"
assert configs["BuildPlugin"]["Node Type"] == "Build Plugin" and configs["BuildPlugin"]["Plugin title"] == "Room Status"
assert wires_for(on_canvas) == {
    (("Start","NodeOut"),("WhenPressed","In1")), (("Status","NodeOut"),("SetStatus","In1")),
    (("Message","NodeOut"),("SetStatus","In2")), (("SetStatus","NodeOut"),("WhenPressed","In2")),
    (("WhenPressed","NodeOut"),("BuildPlugin","Program")), (("BuildPlugin","LiveCode"),("PreviewPanel","code")),
}
def linked_controls(elements, owner):
    result = set()
    for widget in elements:
        if widget["__class__"] != "QSC.QSys.Design.ControlStyle":
            continue
        link = deref(deref(widget["_Value"])["_Link"])
        assert deref(link["_Id"]) is deref(owner["_Id"])
        assert deref(link["_OriginClassName"]) == deref(owner["_FPClassName"])
        result.add(deref(link["_Name"]))
    return result


assert linked_controls(on_canvas, nodes["BuildPlugin"]) == {"Preview","BuildStatus"}
panel, = items(document["_WebPanels"])
# The native Designer resolves the style as the UCI is attached, even for <NONE>.
default_style, = items(document["_Styles"])
assert deref(default_style["_Name"]) == "<NONE>"
assert deref(deref(panel["_Style"])["_Link"]) is default_style
page, = items(panel["_Pages"])
layer, = items(page["_Layers"])
assert not layer["_IsHidden"]
for widget in items(layer["_Children"]) + on_canvas:
    if widget["__class__"] == "QSC.QSys.Design.ControlStyle" and deref(widget["_VisualStyle"])["value__"] == 4:
        assert widget["_TextColor"] in (0xff183442, 0xff23333e) and widget["_Color"] in (0xffeff3f6, 0xfff3f8f9)
assert deref(panel["_Title"]) == "Room Status" and deref(page["_Title"]) == "Controls"
assert linked_controls(items(layer["_Children"]), nodes["PreviewPanel"]) == {"StartMeeting","RoomStatus"}
assert b"source placeholder" not in raw and b"preview placeholder" not in raw
print("PASS: visual starter, 7 embedded components, 6 native wires, independent preview target and both live UCI bindings")
