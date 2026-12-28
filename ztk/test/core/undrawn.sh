#!/bin/sh
# The ground of a chart that is still being drawn, with tiles that take three seconds:
#     test/core/undrawn.sh zig-out/bin/lookout CHART ?FOLDER?
set -eu
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
cp "$2" "$t/"
LOOKOUT_TILE_WAIT_MS=3000 "$1" "$here/undrawn.tcl" "$t/$(basename "$2")" 3000 "${3:-}"
case $2 in *.000)
    cp "$2" "$t/"
    LOOKOUT_TILE_WAIT_MS=3000 "$1" "$here/undrawn.tcl" "$t/$(basename "$2")" 3000 "${3:-}" gone ;;
esac
