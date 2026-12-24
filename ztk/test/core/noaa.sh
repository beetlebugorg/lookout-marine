#!/bin/sh
# The charts from NOAA with the real core and a server on this device:
#     test/core/noaa.sh zig-out/bin/lookout
set -eu
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
python3 "$here/noaa.py" "$here/../../../test/cells" "$t" &
server=$!
trap 'kill $server; rm -rf "$t"' EXIT
while [ ! -f "$t/port" ]; do sleep 0.1; done
run() {
    HOME=$t/home XDG_CONFIG_HOME=$t/home/config XDG_DATA_HOME=$t/home/data XDG_CACHE_HOME=$t/home/cache ZTK_HEADLESS="${ZTK_HEADLESS-1}" "$@"
}
app=$1
run "$app" "$here/noaa.tcl" "$t" first
# The last look was two days ago, and the choice is $1.
old() {
    rm -f "$t/log"
    python3 -I -c '
import json, sys, time
path, choice = sys.argv[1:]
all = json.load(open(path))
groups = [g for g in all.values() if isinstance(g, dict) and "noaa-update-checked" in g]
assert len(groups) == 1
groups[0].update({"noaa-update-checked": int(time.time()) - 2 * 86400, "noaa-update-check": choice})
json.dump(all, open(path, "w"))' "$t/home/config/lookout-marine/settings.json" "$1"
}
for choice in never daily; do
    old $choice
    run "$app" "$here/noaa.tcl" "$t" $choice
done
run "$app" "$here/noaa.tcl" "$t" again
