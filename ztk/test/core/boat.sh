#!/bin/sh
# A script of the tests with a boat: serve-boat.tcl is the NMEA 0183 server.
#     test/core/boat.sh zig-out/bin/lookout test/core/boat.tcl
# After QUIET seconds (8) the boat sends nothing more. With MOVE=1 it really moves:
# east for 5 seconds, and then south. With NEAR=FILE the ship is ten miles off until the
# file exists, and with FLEET=N there are N more vessels. ZTK_HEADLESS= shows the window.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
. "$here/server.sh"
serve "$1" serve-boat.tcl "${QUIET-8}" "${MOVE-}" "${NEAR-}" "${FLEET-0}"
export LOOKOUT_NMEA="127.0.0.1:$port"
"$@"
