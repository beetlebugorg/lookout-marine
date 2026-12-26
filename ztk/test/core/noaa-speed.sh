#!/bin/sh
# How long a new app with no chart needs for the charts of a place, by itself.
#     test/core/noaa-speed.sh zig-out/bin/lookout KEEP ?LON LAT ZOOM?
# KEEP is a folder for the files of NOAA, about 45 MB. The first run fills it
# from charts.noaa.gov. Only the times of the second run count, as the network is
# not in them. The place is Annapolis if nobody gives one.
set -eu
app=$1 keep=$2
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$keep"
t=$(mktemp -d)
python3 "$here/noaa-speed.py" "$keep" "$t" &
server=$!
trap 'kill $server; rm -rf "$t"' EXIT
while [ ! -f "$t/port" ]; do sleep 0.1; done
export HOME=$t/home XDG_CONFIG_HOME=$t/home/config XDG_DATA_HOME=$t/home/data XDG_CACHE_HOME=$t/home/cache ZTK_HEADLESS="${ZTK_HEADLESS-1}"
"$app" "$here/noaa-speed.tcl" "$t" "${3--76.48}" "${4-38.97}" "${5-13}" 2>&1 | grep "^speed"
sort "$t/log" | uniq -d | sed 's/^/speed: FAIL, came two times: /'
