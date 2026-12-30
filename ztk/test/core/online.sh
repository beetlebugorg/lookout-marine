#!/bin/sh
# The online charts with the real core and a server on this device:
#     test/core/online.sh zig-out/bin/lookout US5MD1MC.pmtiles
set -eu
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
python3 "$here/online.py" "$t" &
server=$!
trap 'kill $server 2>/dev/null || :; rm -rf "$t"' EXIT
while [ ! -f "$t/port" ]; do sleep 0.1; done
run() {
    HOME=$t/home XDG_CONFIG_HOME=$t/home/config XDG_DATA_HOME=$t/home/data XDG_CACHE_HOME=$t/home/cache ZTK_HEADLESS=1 "$@"
}
run "$1" "$here/online.tcl" "$t" first
run "$1" "$here/online.tcl" "$t" again
run "$1" "$here/online.tcl" "$t" beside "$2"
kill $server
run "$1" "$here/online.tcl" "$t" away
