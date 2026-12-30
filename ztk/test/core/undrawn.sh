#!/bin/sh
# The ground of a chart that is still being drawn, with tiles that take three seconds:
#     test/core/undrawn.sh zig-out/bin/lookout CHART ?FOLDER?
set -eu
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
# A home of its own: with a saved view, the picture of the start stays until the chart is there.
mkdir "$t/home"
export HOME="$t/home" XDG_CONFIG_HOME="$t/home/config" XDG_DATA_HOME="$t/home/data" XDG_CACHE_HOME="$t/home/cache"
cp "$2" "$t/"
LOOKOUT_TILE_WAIT_MS=3000 "$1" "$here/undrawn.tcl" "$t/$(basename "$2")" 3000 "${3:-}"
case $2 in *.000)
    cp "$2" "$t/"
    LOOKOUT_TILE_WAIT_MS=3000 "$1" "$here/undrawn.tcl" "$t/$(basename "$2")" 3000 "${3:-}" gone
    cp "$2" "$t/"
    LOOKOUT_TILE_WAIT_MS=3000 "$1" "$here/undrawn.tcl" "$t/$(basename "$2")" 3000 "${3:-}" still
    # The same chart in a ZIP, which goes away and comes back.
    mkdir -p "$t/zip/ENC_ROOT/A"
    cp "$2" "$t/zip/ENC_ROOT/A/"
    (cd "$t/zip" && python3 -m zipfile -c "$t/set.zip" ENC_ROOT)
    for how in gone still; do
        LOOKOUT_TILE_WAIT_MS=3000 "$1" "$here/undrawn.tcl" "$t/set.zip/ENC_ROOT/A/$(basename "$2")" 3000 "${3:-}" $how
    done ;;
*)
    # The header and the directories stay whole, and each tile is damaged.
    python3 - "$2" "$t/bad.pmtiles" <<'END'
import sys
b = bytearray(open(sys.argv[1], "rb").read())
at, n = (int.from_bytes(b[i:i + 8], "little") for i in (56, 64))
b[at:at + n] = bytes([0xAA]) * n
open(sys.argv[2], "wb").write(b)
END
    LOOKOUT_TILE_WAIT_MS=500 "$1" "$here/undrawn.tcl" "$t/bad.pmtiles" 500 "${3:-}" bad ;;
esac
