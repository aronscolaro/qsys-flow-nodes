"""Refresh the Mac preview's schematic snapshot from Visual Lua.qsys. Requires nrbf==0.1.2."""
import gzip
import json
from pathlib import Path
from nrbf import NRBFParser

folder = Path(__file__).resolve().parents[1]
project = folder.parent / "Visual Lua.qsys"
data = project.read_bytes()
parser = NRBFParser(gzip.decompress(data[data.index(b"\x1f\x8b\x08"):]))
parser._resolve = lambda item: item
document = parser.parse()


def ref(obj):
    while isinstance(obj, dict) and "__ref__" in obj:
        obj = parser.objects[obj["__ref__"]]
    return obj


def items(obj):
    obj = ref(obj)
    if isinstance(obj, list):
        return [ref(x) for x in obj]
    if "items" in obj:
        return items(obj["items"])
    return items(obj["_items"])[:obj["_size"]]


page, = items(document["_Pages"])
nodes, wires = [], []
for item in items(ref(page["_CurrentLayer"])["_Children"]):
    kind = item["__class__"].rsplit(".", 1)[-1]
    if kind == "Component":
        position, size = ref(item["_Position"]), ref(item["_Size"])
        title, _, detail = ref(item["_Label"]).partition(" · ")
        color = item["_Color"]
        pins = [{"id": ref(p["CodeName"]), "label": ref(p["PrettyName"]),
                 "out": ref(p["Direction"])["value__"] == 2}
                for p in items(item["PinProvider+_Pins"])]
        nodes.append({"id": ref(item["_CodeName"]), "title": title, "detail": detail,
                      "x": position["_x"], "y": position["_y"], "width": size["_width"], "height": size["_height"],
                      "color": "#%06x" % (color & 0xFFFFFF), "pins": pins})
    if kind == "Wire":
        ends = []
        for endpoint in ("_PinA", "_PinB"):
            pin = ref(item[endpoint])
            ends.append([ref(ref(pin["Provider"])["_CodeName"]), ref(pin["CodeName"])])
        wires.append(ends)

model = {"file": project.name, "title": ref(page["_Title"]), "nodes": nodes, "wires": wires}
(folder / "schematic.json").write_text(json.dumps(model, ensure_ascii=False, indent=2) + "\n")
