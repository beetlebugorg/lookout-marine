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
run "$1" "$here/noaa.tcl" "$t" first
run "$1" "$here/noaa.tcl" "$t" again
