#!/bin/sh
# The examples of the pages about the commands, in a home folder of its own, with
# a boat (serve-boat.tcl) and a ship on its way to it:
#     test/core/reference.sh zig-out/bin/lookout CHART.pmtiles
set -e
here=$(cd "$(dirname "$0")" && pwd)
. "$here/server.sh"
serve "$1" serve-boat.tcl 600 ""
export LOOKOUT_NMEA="127.0.0.1:$port"
"$1" "$here/reference.tcl" "$here/../../../docs/docs/developer-guide/commands" "$2"
