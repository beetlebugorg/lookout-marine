#!/bin/sh
# Takes the pictures of the guide with the real app, and with no window:
#
#   sh design/guide.sh HOME FOLDER [SCENE ...]
#
# HOME is a home folder with charts that are ready, as scripts/film.sh leaves one in
# FOLDER/home. It stays as it is: the app gets a copy. FOLDER gets NAME.png.
# CELLS is the folder of cells for the scene `coming`.
set -eu
[ $# -ge 2 ] || { sed -n '4,8p' "$0" >&2; exit 2; }
from=$(cd "$1" && pwd); mkdir -p "$2"; out=$(cd "$2" && pwd); shift 2
cd "$(dirname "$0")/.."; app=$PWD/zig-out/bin/lookout; design=$PWD/design
[ $# -gt 0 ] || set -- first coming sail alarm swing drag ring
export ZTK_SCALE="${ZTK_SCALE-1.8}"
for scene; do (
    here=$PWD/test/core; . test/core/server.sh
    serve "$app" ../../design/guide-boat.tcl "$scene"
    unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME
    export LOOKOUT_MULTI=1
    if [ "$scene" = first ] || [ "$scene" = coming ]; then unset LOOKOUT_NMEA; else cp -a "$from/." "$HOME"; export LOOKOUT_NMEA="127.0.0.1:$port"; fi
    "$app" "$design/guide.tcl" "$out" "$scene" "${CELLS-}"
); done
