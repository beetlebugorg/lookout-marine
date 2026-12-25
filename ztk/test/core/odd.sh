#!/bin/sh
# Odd values from the network, with the real core, the real plugin, and the real screen:
#     test/core/odd.sh zig-out/bin/lookout signalk
#     test/core/odd.sh zig-out/bin/lookout nmea0183
# The cases are in plugins/PLUGIN/odd.tcl. Each one takes about 8 seconds.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
. "$here/server.sh"
serve "$1" serve-odd.tcl "$2"
# With no address the plugin tries the usual port, and a source there would mix in.
if [ "$2" = nmea0183 ]; then export LOOKOUT_NMEA="127.0.0.1:$port"; else export LOOKOUT_NMEA=127.0.0.1:1; fi
"$1" "$here/odd.tcl" "$2" "$port" "$t/case"
