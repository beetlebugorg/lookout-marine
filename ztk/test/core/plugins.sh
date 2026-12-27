#!/bin/sh
# A plugin of somebody else, from the file to the end, with the real core and
# a real module:
#     test/core/plugins.sh zig-out/bin/lookout
# The test packs a module of the app under a name of its own.
set -e
here=$(cd "$(dirname "$0")" && pwd)
app=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT
export HOME="$home" XDG_CONFIG_HOME="$home/config" XDG_DATA_HOME="$home/data" ZTK_HEADLESS="${ZTK_HEADLESS-1}"
python3 - "$here/../../app/guests/ownship.wasm" "$home" <<'PY'
import json, sys, zipfile
wasm, home = open(sys.argv[1], "rb").read(), sys.argv[2]
length = {"key": "length", "label": "Length", "kind": "number", "min": 1, "max": 24, "default": 6}
def pack(name, version, rights, more={}):
    m = {"id": "org.example.test", "name": "Test", "version": version, "api": "1.0.0", "rights": rights, "work": True, "settings": [length], **more}
    with zipfile.ZipFile(f"{home}/{name}.lkplug", "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("manifest.json", json.dumps(m))
        z.writestr("plugin.wasm", wasm)
pack("one", "1.0.0", ["read-boat", "draw"])
pack("two", "2.0.0", ["read-boat", "draw", "http"], {"hosts": {"http": ["example.com"]}})
open(f"{home}/text.lkplug", "w").write("no plugin")
PY
for step in first again; do "$app" "$here/plugins.tcl" $step "$home"; done
