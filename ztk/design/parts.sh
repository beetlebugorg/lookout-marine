#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: MIT
#
# Draws the parts of the window for the guide with the real app and no window, as
# design/parts.tcl does it, with the charts of HOME and a boat that is made up:
#
#   sh design/parts.sh HOME FOLDER
#
# HOME is a home folder with the charts of California that are ready, as `guide.sh HOME FOLDER prepare`
# makes it. It stays as it is: the app gets a copy. FOLDER gets window-parts.svg and
# phone-parts.svg, each with a PNG inside; docs/pictures.sh pack makes it a JPEG.
# It stops with 1 when a part is gone from the app, or when the list below the
# picture in the guide has other numbers or names than the picture.
set -eu
[ $# = 2 ] || { sed -n '5,14p' "$0" >&2; exit 2; }
mkdir -p "$1" "$2"; from=$(cd "$1" && pwd); out=$(cd "$2" && pwd)
cd "$(dirname "$0")/.."; app=$PWD/zig-out/bin/lookout
page=$PWD/../docs/docs/user-guide/chart-window.md
here=$PWD/test/core; . test/core/server.sh
# The boat has a speed, so that its numbers show. No ship comes near: its alarm
# stands in the picture then.
serve "$app" ../../design/guide-boat.tcl parts
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME
cp -a "$from/." "$HOME"
export LOOKOUT_NMEA="127.0.0.1:$port" LOOKOUT_MULTI=1 ZTK_SCALE="${ZTK_SCALE-2}"
mkdir "$t/parts"
"$app" design/parts.tcl "" "$t/parts"

# The numbers and the names of the list below the picture NAME.svg in the guide
listed() {
    awk -v pic="img/$1.svg)" 'index($0, pic) { on = 1; next }
        on && /^[0-9]+\. \*\*/ { n++; print; next }
        on && n && /^[^0-9 ]/ { exit }' "$page" | sed 's/^\([0-9]*\)\. \*\*\(.*\)\.\*\*.*/\1	\2/'
}
bad=0
for pair in wide:window-parts phone:phone-parts; do
    name=${pair%%:*} file=${pair#*:}
    cut -f1,2 "$t/parts/parts-$name.tsv" > "$t/drawn"
    listed "$file" > "$t/listed"
    if ! cmp -s "$t/drawn" "$t/listed"; then
        echo "parts.sh: the list below $file.svg in $page differs from the picture (< picture, > page):" >&2
        diff "$t/drawn" "$t/listed" >&2 || :
        bad=1
    fi
    mv "$t/parts/parts-$name.svg" "$out/$file.svg"
done
exit $bad
