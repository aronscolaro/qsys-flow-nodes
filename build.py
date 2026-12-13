"""Build the native authoring plugin and embed current Lua snapshots in the example designs."""
from hashlib import md5
from pathlib import Path
from shutil import which
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo
import gzip
import os
import subprocess

ROOT = Path(__file__).resolve().parent
SRC = ROOT / "src"
EDITOR_ID = "9619fc34-da74-48a2-a998-19a1c2ce682c"
MARKER = b"-- Flow Nodes source placeholder\n"
PREVIEW_MARKER = b"-- Room Status preview placeholder\n"
DEVELOPER_CREDIT = 'local developerCredit = "Developed by Aron Scolaro - aronscolaro.com  |  GPLv3"'


def encode_string(data):
    size = len(data)
    prefix = bytearray()
    while size >= 128:
        prefix.append((size & 127) | 128)
        size >>= 7
    prefix.append(size)
    return bytes(prefix) + data


def build_starter(template_name, snapshots):
    template = (SRC / template_name).read_bytes()
    offset = template.index(b"\x1f\x8b\x08")
    layout = gzip.decompress(template[offset:])
    for marker, plugin_id, source, count in snapshots:
        embedded = encode_string(marker)
        prefix = f"%PLUGIN%_{plugin_id}_%FP%_".encode()
        original = prefix + md5(marker).hexdigest().encode()
        updated = prefix + md5(source).hexdigest().encode()
        assert layout.count(embedded) == count and original in layout, template_name
        layout = layout.replace(original, updated).replace(embedded, encode_string(source))
    return template[:offset] + gzip.compress(layout, compresslevel=9, mtime=0)


def read(name):
    return (SRC / name).read_text(encoding="utf-8")


def literal(body):
    marker = "="
    while "]" + marker + "]" in body:
        marker += "="
    return "[" + marker + "[\n" + body + "]" + marker + "]"


def plugin_sources():
    panel, runtime = read("panel.lua"), read("runtime.lua")
    compiler = "\n".join([
        DEVELOPER_CREDIT,
        "local generatedUI = " + literal(read("generated-ui.lua")),
        "local previewAdapter = " + literal(read("preview-adapter.lua")),
        read("export.lua"), read("catalog.lua"), read("compiler.lua"),
    ])
    editor = "\n".join([
        "-- SPDX-License-Identifier: GPL-3.0-only", "-- Flow Nodes for Q-SYS", "local spec = {}", "local standaloneRuntime = " + literal("\n".join([DEVELOPER_CREDIT, panel, runtime])),
        compiler, panel, read("visual-panel.lua"), read("visual-runtime.lua"),
        "if Controls and not isVisual(nodeRole(Properties)) then", runtime, "end", ""
    ])
    return editor.encode(), compiler


def compile_example(compiler, preview=False):
    lua = os.getenv("LUA") or which("lua5.3") or which("lua53") or which("lua")
    if not lua:
        raise RuntimeError("Install Lua 5.3 or set LUA to its executable.")
    script = compiler + '\nassert(_VERSION == "Lua 5.3", "Use Lua 5.3 to match Q-SYS.")\n'
    script += 'local graph, roots = dofile("src/room-status.lua")\n'
    mode = "true" if preview else "false"
    script += f'local code = compileVisual(graph, roots, "Room Status", 1, {mode})\nio.write(code)\n'
    return subprocess.run([lua, "-"], cwd=ROOT, input=script.encode(), stdout=subprocess.PIPE, check=True).stdout


def build():
    import re
    editor, compiler = plugin_sources()
    example = compile_example(compiler)
    preview = compile_example(compiler, preview=True)
    preview_id = re.search(rb'\["Id"\]="([a-f0-9-]+)"', preview).group(1).decode()
    files = {
        "Flow Nodes.qplug": editor,
        "Room Status.qplug": example,
        "Visual Lua.qsys": build_starter("visual-layout.qsys.in", [
            (MARKER, EDITOR_ID, editor, 6), (PREVIEW_MARKER, preview_id, preview, 1)]),
        "Meeting Room.qsys": build_starter("starter-layout.qsys.in", [(MARKER, EDITOR_ID, editor, 2)]),
    }
    for name, payload in files.items():
        (ROOT / name).write_bytes(payload)
    files["README.md"] = (ROOT / "README.md").read_bytes()
    files["LICENSE"] = (ROOT / "LICENSE").read_bytes()
    with ZipFile(ROOT / "Flow Nodes.zip", "w") as package:
        for name, payload in files.items():
            entry = ZipInfo(name, (2026, 12, 12, 0, 0, 0))
            entry.compress_type = ZIP_DEFLATED
            entry.external_attr = 0o100644 << 16
            package.writestr(entry, payload)


if __name__ == "__main__":
    build()
