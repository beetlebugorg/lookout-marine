#!/bin/sh
# The sheet of all interactions, from the true app with a boat that a server makes up:
#     test/smooth/walk.sh zig-out/bin/lookout ?390x844? ?FOLDER?
# It writes FOLDER/found.tsv and six pictures of each interaction, and then the
# report: FOLDER/index.html, and a page for each interaction. It ends with 1 when a
# motion is other than in the golden of this size, golden/SIZE.tsv.
#
# GOLDEN=write writes that file anew, from three runs. FIRM=1 is the test of each push:
# it makes no pictures, it does each interaction that is other than the golden twice
# more, and it ends with 1 only for what is other in all three. ZTK_HEADLESS= shows the
# window, for the true rate of pictures.
set -eu
mine=$(cd "$(dirname "$0")" && pwd)
app=$1 size=${2:-390x844} out=${3:-$mine/out}
mkdir -p "$out"
out=$(cd "$out" && pwd)
# server.sh finds its server beside itself, by the name `here`.
here=$(cd "$mine/../core" && pwd)
. "$here/server.sh"
serve "$app" serve-boat.tcl 600 ""
export LOOKOUT_NMEA="127.0.0.1:$port"
# A script of the app sees no environment, so the recorder gets a word for a true window.
window=
[ -n "${ZTK_HEADLESS-1}" ] && [ "${ZTK_HEADLESS-1}" != 0 ] || window=-window
if [ -n "${FIRM-}" ] && [ "${GOLDEN-}" != write ]; then
    rm -f "$out/firm.tsv"
    names=
    for try in 1 2 3; do
        # shellcheck disable=SC2086 # the names of the interactions are single words
        "$app" "$mine/walk.tcl" "$size" "$out" $window -numbers $names
        ! ZTK_HEADLESS=1 "$app" "$mine/sheet.tcl" "$out" "$mine/golden/$size.tsv" firm || exit 0
        [ -s "$out/firm.tsv" ] || exit 1
        names=$(cut -f1 "$out/firm.tsv" | sort -u | tr '\n' ' ')
        echo "try $try, other than the golden: $names"
    done
    exit 1
fi
"$app" "$mine/walk.tcl" "$size" "$out" $window
echo "the report: $out/index.html"
if [ "${GOLDEN-}" != write ]; then
    ZTK_HEADLESS=1 "$app" "$mine/sheet.tcl" "$out" "$mine/golden/$size.tsv"
    exit
fi
# The golden. Its report with the pictures stays in FOLDER, and the night keeps it.
ZTK_HEADLESS=1 "$app" "$mine/sheet.tcl" "$out" "$mine/golden/$size.tsv" write
# Two runs more, to mark what comes only in some runs.
for run in 2 3; do
    "$app" "$mine/walk.tcl" "$size" "$out/run$run" $window -numbers
    ZTK_HEADLESS=1 "$app" "$mine/sheet.tcl" "$out/run$run" "$mine/golden/$size.tsv" settle
done
