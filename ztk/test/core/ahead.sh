#!/bin/sh
# A boat that sails to shallow water, with the real core, a real chart, and an NMEA source:
#
#   test/core/ahead.sh zig-out/bin/lookout CHART.pmtiles
#
# CHART is the harbor of Annapolis, made with tile57 from US5MD1MC of NOAA.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
. "$here/server.sh"
serve "$1" serve-odd.tcl nmea0183
export LOOKOUT_NMEA="127.0.0.1:$port"
"$1" "$here/ahead.tcl" "$2" "$t/case"
