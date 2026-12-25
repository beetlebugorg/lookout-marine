#!/bin/sh
# The online charts with the real core and a server on this device:
#     test/core/online.sh zig-out/bin/lookout
set -eu
here=$(cd "$(dirname "$0")" && pwd)
. "$here/server.sh"
pace=0.01
serve "$1" serve-online.tcl
export ZTK_HEADLESS=1
"$1" "$here/online.tcl" "$t" first
"$1" "$here/online.tcl" "$t" again
