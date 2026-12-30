#!/bin/sh
# A plugin of somebody else, from the file to the end, with the real core and
# a real module:
#     test/core/plugins.sh zig-out/bin/lookout WASM
# WASM is any plugin, for example zig-out/plugins/org.beetlebug.ownship.wasm of the core. The test
# packs it under a name of its own.
set -e
here=$(cd "$(dirname "$0")" && pwd)
app=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT
export HOME="$home" XDG_CONFIG_HOME="$home/config" XDG_DATA_HOME="$home/data" ZTK_HEADLESS="${ZTK_HEADLESS-1}"
python3 - "$2" "$home" <<'PY'
import json, sys, zipfile
wasm, home = open(sys.argv[1], "rb").read(), sys.argv[2]
own = "org.example.test"
number = {"key": "length", "label": "Length", "kind": "number", "min": 1, "max": 24, "default": 6}
def pack(name, id, version, rights):
    m = {"id": id, "name": "Test", "api": 1, "version": version, "capabilities": rights,
         "settings": {"groups": [{"label": "Test", "tab": "vessels", "fields": [number]}]}}
    with zipfile.ZipFile(f"{home}/{name}.lkplug", "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("manifest.json", json.dumps(m))
        z.writestr(f"{id}.wasm", wasm)
pack("one", own, "1.0", ["vessel.read", "overlay.draw"])
pack("two", own, "2.0", ["vessel.read", "overlay.draw", {"net.http": ["example.com"]}])
pack("theirs", "org.beetlebug.ais", "9.0", ["ais.read"])
open(f"{home}/text.lkplug", "w").write("no plugin")
PY
for step in first again; do "$app" "$here/plugins.tcl" $step "$home"; done
"$app" "$here/install.screen.tcl" pages "$home"
