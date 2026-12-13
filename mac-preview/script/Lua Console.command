#!/bin/bash
set -euo pipefail
folder="$(cd "$(dirname "$0")" && pwd)"
app="$folder/Flow Nodes Preview.app/Contents"
if [[ $# -gt 0 ]]; then
    exec "$app/Helpers/lua" "$@"
fi
export FLOW_NODES_PREVIEW_RESOURCES="$app/Resources"
exec "$app/Helpers/lua" -i -e '
    local path = assert(os.getenv("FLOW_NODES_PREVIEW_RESOURCES"))
    assert(loadfile(path .. "/host.lua"))()
    openPreview(path .. "/Room Status.qplug")
    print("Room Status is loaded. To press its button, enter the line below.")
    print([[print(pressControl("StartMeeting").values.RoomStatus)]])
'
