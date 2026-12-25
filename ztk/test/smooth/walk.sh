#!/bin/sh
# The sheet of all interactions, from the true app with a boat that a server makes up:
#     test/smooth/walk.sh zig-out/bin/lookout ?390x844? ?FOLDER?
# It writes FOLDER/found.tsv and six pictures of each interaction, and then the
# report: FOLDER/index.html, and a page for each interaction. It ends with 1 when a
# motion is other than in the golden of this size, golden/SIZE.tsv. GOLDEN=write
# writes that file anew, and the report of it into golden/SIZE/. ZTK_HEADLESS= shows the window, for the true rate of pictures.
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
"$app" "$mine/walk.tcl" "$size" "$out" $window
echo "the report: $out/index.html"
if [ "${GOLDEN-}" != write ]; then
    ZTK_HEADLESS=1 "$app" "$mine/sheet.tcl" "$out" "$mine/golden/$size.tsv"
    exit
fi
# The golden, and its report in the project: golden/SIZE/index.html. The pictures
# become small WebP files, so this needs python3 with Pillow.
ZTK_HEADLESS=1 "$app" "$mine/sheet.tcl" "$out" "$mine/golden/$size.tsv" write
keep="$mine/golden/$size"
rm -rf "$keep"
mkdir -p "$keep"
cp "$out/found.tsv" "$keep/"
python3 - "$out" "$keep" <<'PY'
import glob, os, sys
from PIL import Image
for f in glob.glob(os.path.join(sys.argv[1], '*.png')):
    i = Image.open(f).convert('RGB')
    i.thumbnail((480, 480))
    i.save(os.path.join(sys.argv[2], os.path.basename(f)[:-4] + '.webp'), quality=45, method=6)
PY
ZTK_HEADLESS=1 "$app" "$mine/sheet.tcl" "$keep" "$mine/golden/$size.tsv"
echo "the golden report: $keep/index.html"
