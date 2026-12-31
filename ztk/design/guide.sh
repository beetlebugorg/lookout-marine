#!/bin/sh
# Takes the pictures of the guide with the real app, and with no window:
#
#   sh design/guide.sh HOME FOLDER [SCENE ...]
#
# HOME is a home folder for the app, with charts that are ready. It stays as it is: the
# app gets a copy. FOLDER gets NAME.png. CELLS is a folder of cells, such as ENC_ROOT of
# the NOAA file for California. This fills an empty HOME from it, one time:
#
#   CELLS=ENC_ROOT sh design/guide.sh HOME FOLDER prepare
#
# The scene `loading` needs CELLS too. With no SCENE it makes all pictures of the
# Golden Gate. `swing`, `drag`, and `ring` are the night at anchor off Annapolis: name
# them, with a HOME of Maryland.
set -eu
[ $# -ge 2 ] || { sed -n '4,14p' "$0" >&2; exit 2; }
mkdir -p "$1" "$2"; from=$(cd "$1" && pwd); out=$(cd "$2" && pwd); shift 2
if [ -n "${CELLS-}" ]; then CELLS=$(cd "$CELLS" && pwd); fi
cd "$(dirname "$0")/.."; app=$PWD/zig-out/bin/lookout; design=$PWD/design
[ $# -gt 0 ] || set -- first loading sail bay bay-alarm
export ZTK_SCALE="${ZTK_SCALE-1.8}"
for scene; do (
    if [ "$scene" = prepare ]; then
        [ -n "${CELLS-}" ] || { echo "guide.sh: name the folder of the cells in CELLS" >&2; exit 2; }
        unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME LOOKOUT_NMEA
        HOME=$from ZTK_HEADLESS=1 LOOKOUT_MULTI=1 "$app" "$design/guide.tcl" "$out" prepare "$CELLS"
        exit
    fi
    here=$PWD/test/core; . test/core/server.sh
    serve "$app" ../../design/guide-boat.tcl "$scene"
    unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME
    export LOOKOUT_MULTI=1
    if [ "$scene" = first ] || [ "$scene" = loading ]; then unset LOOKOUT_NMEA; else cp -a "$from/." "$HOME"; export LOOKOUT_NMEA="127.0.0.1:$port"; fi
    "$app" "$design/guide.tcl" "$out" "$scene" "${CELLS-}"
); done
