#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
project="$(dirname "$root")"
bundle="$root/dist/Flow Nodes Preview.app"
mode="${1:-run}"
case "$mode" in run|--package|--verify|--isolated|--capture) ;; *) echo 'Usage: build_and_run.sh [--verify | --package | --isolated | --capture /absolute/image.png]' >&2; exit 2 ;; esac
if [[ "$mode" == "--capture" && "${2:-}" != /* ]]; then echo 'Provide an absolute output PNG path.' >&2; exit 2; fi
tempdir="$(mktemp -d "${TMPDIR:-/tmp}/flow-nodes-mac.XXXXXX")"
trap 'rm -rf "$tempdir"' EXIT

# A pinned upstream Lua release supplies both the embedded VM and the stock Terminal interpreter.
archive="${LUA_TARBALL:-$tempdir/lua-5.3.6.tar.gz}"
if [[ -z "${LUA_TARBALL:-}" ]]; then
    curl -fsSL 'https://www.lua.org/ftp/lua-5.3.6.tar.gz' -o "$archive"
fi
actual="$(shasum -a 256 "$archive" | awk '{print $1}')"
[[ "$actual" == fc5fd69bb8736323f026672b1b7235da613d7177e72558893a0bdcd320466d60 ]] || { echo 'Lua archive checksum mismatch' >&2; exit 1; }
tar -xzf "$archive" -C "$tempdir"
source_dir="$tempdir/lua-5.3.6"
export MACOSX_DEPLOYMENT_TARGET=13.0
make -s -j4 -C "$source_dir/src" macosx >"$tempdir/lua-build.log"
distribution="$tempdir/distribution"
executable=FlowNodesMacDemo
identifier=local.flownodes.macpreview
app_name="Flow Nodes Preview"
if [[ "$mode" == "--isolated" || "$mode" == "--capture" ]]; then
    executable=FlowNodesWindowQA
    identifier=local.flownodes.windowcheck
    app_name="Flow Nodes Window Check"
    bundle="${TMPDIR:-/tmp}/FlowNodesWindowChecks/$app_name.app"
fi
stage="$distribution/$app_name.app/Contents"
mkdir -p "$stage/"{MacOS,Resources,Helpers}
xcrun clang -O2 -fobjc-arc -framework AppKit -framework WebKit -I"$source_dir/src" "$root/Preview.m" "$source_dir/src/liblua.a" -o "$stage/MacOS/$executable"
cp "$source_dir/src/lua" "$stage/Helpers/lua"
cp "$source_dir/doc/readme.html" "$stage/Resources/Lua License.html"
cp "$root/host.lua" "$root/studio.lua" "$root/editor.html" "$root/editor.css" "$root/graph.js" "$root/editor.js" "$project/Flow Nodes.qplug" "$project/Room Status.qplug" "$project/src/room-status.lua" "$stage/Resources/"
cat >"$stage/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$executable</string>
<key>CFBundleIdentifier</key><string>$identifier</string>
<key>CFBundleName</key><string>$app_name</string>
<key>CFBundleVersion</key><string>2</string>
<key>CFBundleShortVersionString</key><string>2.1</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
codesign --force --sign - "$stage/Helpers/lua" >/dev/null
codesign --force --sign - "$distribution/$app_name.app" >/dev/null
codesign --verify --strict --deep "$distribution/$app_name.app"
cp "$root/script/Lua Console.command" "$distribution/Lua Console.command"
cp "$root/Delayed Room Status.flownodes" "$distribution/"

# Stage a complete bundle so deleted resources from an earlier release do not survive.
# An editing session stays open until the person using it closes the window.
parent="$(dirname "$bundle")"
mkdir -p "$parent"
installed_stage="$(mktemp -d "$parent/.flow-nodes-build.XXXXXX")"
ditto --norsrc --noextattr "$distribution/$app_name.app" "$installed_stage/$app_name.app"
if [[ -d "$bundle" ]]; then mv "$bundle" "$installed_stage/previous.app"; fi
if ! mv "$installed_stage/$app_name.app" "$bundle"; then
    if [[ -d "$installed_stage/previous.app" ]]; then mv "$installed_stage/previous.app" "$bundle"; fi
    exit 1
fi
rm -rf "$installed_stage"

if [[ "$mode" == "--isolated" || "$mode" == "--capture" ]]; then
    # This executable is used only by disposable verification windows.
    pkill -x FlowNodesWindowQA 2>/dev/null || true
    if [[ "$mode" == "--capture" ]]; then open -g -n "$bundle" --args --capture "$2"
    else open -g -n "$bundle" --args --isolated; fi
    exit 0
fi
cp "$distribution/Lua Console.command" "$root/dist/Lua Console.command"
(cd "$distribution" && /usr/bin/zip -q -r "$tempdir/mac-preview.zip" "$app_name.app" "Lua Console.command" "Delayed Room Status.flownodes")
mv "$tempdir/mac-preview.zip" "$root/dist/Flow Nodes for Mac.zip"
if [[ "$mode" == "--package" ]]; then exit 0; fi
open "$bundle"
if [[ "$mode" == "--verify" ]]; then
    for n in {1..15}; do
        if pgrep -x FlowNodesMacDemo >/dev/null; then exit 0; fi
        sleep 0.2
    done
    exit 1
fi
