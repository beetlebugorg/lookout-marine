#!/bin/sh
# A script of the tests with a Signal K server, serve-signalk.tcl, on this computer:
#     test/core/signalk.sh zig-out/bin/lookout test/core/signalk.tcl
# The script runs two times with one new folder for its settings: `choose PORT`, and
# then `again`, which must find the server with no command.
# NEARBY=1 says on the network that the server is there, for nearby.screen.tcl. It
# needs a running avahi-daemon and avahi-publish.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
. "$here/server.sh"
unset LOOKOUT_NMEA
serve "$1" serve-signalk.tcl "$(if [ -n "${NEARBY-}" ]; then echo 0.0.0.0; else echo 127.0.0.1; fi)"
if [ -n "${NEARBY-}" ]; then
    avahi-publish -s 'Signal K of Aurora' _signalk-ws._tcp "$port" &
    more=$!
    "$@" choose "$port"
else
    "$@" choose "$port"
    "$@" again
fi
