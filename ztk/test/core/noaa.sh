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
export HOME=$t/home XDG_CONFIG_HOME=$t/home/config XDG_DATA_HOME=$t/home/data XDG_CACHE_HOME=$t/home/cache ZTK_HEADLESS="${ZTK_HEADLESS-1}"
app=$1
"$app" "$here/noaa.tcl" "$t" first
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
json.dump(all, open(path, "w"))' "$(find "$t/home" -name settings.json)" "$1"
}
for choice in never daily; do
    old $choice
    "$app" "$here/noaa.tcl" "$t" $choice
done
"$app" "$here/noaa.tcl" "$t" again

# Another device. The app asks for its end with the file `kill`, and gets no
# warning. A test that failed before that ends by itself.
killed() {
    rm -f "$t/log" "$t/kill"
    "$app" "$here/noaa.tcl" "$t" "$1" &
    it=$!
    while kill -0 $it 2>/dev/null && [ ! -f "$t/kill" ]; do sleep 0.1; done
    kill -9 $it 2>/dev/null || true
    status=0
    wait $it 2>/dev/null || status=$?
    [ "$status" = 137 ] || { echo "FAIL: $1 ended with $status and not by the kill"; exit 1; }
}
rm -rf "$t/home"
killed cut
rm "$t/slow"
killed goes-on
rm -f "$t/log"
"$app" "$here/noaa.tcl" "$t" stays

# Another device, where the charts come by themselves
rm -rf "$t/home"
rm -f "$t/log" "$t/kill"
"$app" "$here/noaa.tcl" "$t" looks
rm -f "$t/log"
"$app" "$here/noaa.tcl" "$t" looked

# Another device, where a new edition comes while its chart is on the screen, with
# prepared charts and with those that draw from their own files
for live in false true; do
    for end in stop fails; do
        rm -rf "$t/home"
        rm -f "$t/log" "$t/new" "$t/shoal"
        mkdir -p "$t/home/config/lookout-marine"
        echo "{\"chartsets\": {\"from-files\": $live}}" > "$t/home/config/lookout-marine/settings.json"
        "$app" "$here/noaa.tcl" "$t" $end
    done
done
