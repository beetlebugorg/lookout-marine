#!/bin/sh
# The sheet of all interactions, from the true app with a boat that a server makes up:
#     test/smooth/walk.sh zig-out/bin/lookout ?390x844? ?FOLDER?
# It writes FOLDER/found.tsv and six pictures of each interaction, and then
# FOLDER/sheet.html. ZTK_HEADLESS= shows the window, for the true rate of pictures.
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
"$app" "$mine/walk.tcl" "$size" "$out"
ZTK_HEADLESS=1 "$app" "$mine/sheet.tcl" "$out"
echo "the sheet: $out/sheet.html"
