#!/bin/sh
# The charts from NOAA with the real core and a server on this device:
#     test/core/noaa.sh zig-out/bin/lookout
set -eu
here=$(cd "$(dirname "$0")" && pwd)
. "$here/server.sh"
app=$1
pace=0.01
serve "$app" serve-noaa.tcl "$here/../../../test/cells"
"$app" "$here/noaa.tcl" "$t" first
# The last look was two days ago, and the choice is $1.
old() {
    rm -f "$t/log"
    "$app" "$here/make-old.tcl" "$t/home/config/lookout-marine/settings.json" "$1"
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
