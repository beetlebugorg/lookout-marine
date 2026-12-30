#!/bin/sh
# How long a new app with no chart needs for the charts of a place, by itself.
#     test/core/noaa-speed.sh zig-out/bin/lookout KEEP ?LON LAT ZOOM?
# KEEP is a folder with the files of NOAA that are on this computer already, about 45 MB:
# the list and the ZIP of each chart, with the names that NOAA gives them. This loads
# nothing. At a file that is not there it stops, and names it. The place is Annapolis if
# nobody gives one.
set -eu
[ -n "${LOOKOUT_OFFLINE-}" ] || LOOKOUT_OFFLINE=1 exec python3 "$(dirname "$0")/../offline.py" sh "$0" "$@"
app=$1 keep=$2
here=$(cd "$(dirname "$0")" && pwd)
[ -d "$keep" ] || { echo "speed: there is no folder $keep"; exit 1; }
t=$(mktemp -d)
python3 "$here/noaa-speed.py" "$keep" "$t" &
server=$!
trap 'kill $server; rm -rf "$t"' EXIT
while [ ! -f "$t/port" ]; do sleep 0.1; done
export HOME=$t/home XDG_CONFIG_HOME=$t/home/config XDG_DATA_HOME=$t/home/data XDG_CACHE_HOME=$t/home/cache ZTK_HEADLESS="${ZTK_HEADLESS-1}"
"$app" "$here/noaa-speed.tcl" "$t" "${3--76.48}" "${4-38.97}" "${5-13}" 2>&1 | grep "^speed" || true
[ ! -f "$t/lacks" ] || { echo "speed: FAIL, not in $keep: $(cat "$t/lacks")"; exit 1; }
sort "$t/log" | uniq -d | sed 's/^/speed: FAIL, came two times: /'
