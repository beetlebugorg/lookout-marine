#!/bin/sh
# The alarms of the app that need no choice of a person, with the real core, a real chart,
# and an NMEA source: a wreck and a rock ahead, and too little water below the sounder.
#
#   test/core/danger.sh zig-out/bin/lookout CHART.pmtiles
#
# CHART is the harbor of Annapolis, made with tile57 from US5MD1MC of NOAA. Shallow water
# ahead is in ahead.sh. The lines "measured" have the numbers that the guide names.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
bad=0
for case in wreck rock obstruction sounder; do (
    . "$here/server.sh"
    serve "$1" serve-odd.tcl nmea0183
    export LOOKOUT_NMEA="127.0.0.1:$port"
    "$1" "$here/danger.tcl" "$2" "$t/case" $case
) || bad=1; done
exit $bad
