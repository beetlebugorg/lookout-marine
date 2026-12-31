#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: MIT
#
# docs/pictures.sh with a release of this test, a folder that curl reads:
#
#   sh docs/test/pictures.sh
#
# Needs ImageMagick, unzip, and zip, as the job "Pictures" has them.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
for c in convert unzip zip; do command -v $c > /dev/null || { echo "not run: no $c"; exit 0; }; done
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
bad=0
is() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: $2, and not $3"; bad=1; fi; }
pics() { sh "$here/pictures.sh" "$@" > "$t/out" 2>&1; }
sum() { if command -v sha256sum > /dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }
export XDG_CACHE_HOME=$t/cache PICTURES_IMG=$t/img PICTURES_BASE=file://$t/release

# ---- pack ----
mkdir -p "$t/in" "$t/release"
# A wide picture with noise, larger than 200 KB at any quality of 90, and a small one.
convert -size 1800x1260 plasma:fractal -seed 7 "$t/in/rest.png"
convert -size 702x1519 xc:navy "$t/in/phone-menu.png"
convert -size 40x30 xc:white "$t/in/ready.webp"; convert -size 40x30 xc:white "$t/in/ready.jpg"
pics pack "$t/in" "$t/release" test1
is "pack makes the set" "$(ls "$t/release" | tr '\n' ' ')" "pictures-test1.tar pictures.tsv "
tar -tf "$t/release/pictures-test1.tar" | sort > "$t/names"
is "each PNG becomes a WebP and a JPEG, a WebP and a JPEG go in as they are" "$(tr '\n' ' ' < "$t/names")" "phone-menu.jpg phone-menu.webp ready.jpg ready.webp rest.jpg rest.webp "
mkdir "$t/x"; tar -xf "$t/release/pictures-test1.tar" -C "$t/x"
is "each picture has at most 200 KB" "$(find "$t/x" -type f -size +200k | wc -l | tr -d ' ')" 0
is "the wide one is 1500 wide" "$(identify -format '%w' "$t/x/rest.webp")/$(identify -format '%w' "$t/x/rest.jpg")" 1500/1500
is "a picture with no text of a camera" "$(identify -format '%[EXIF:*]' "$t/x/rest.jpg")" ""
is "the list names the set with its sha256" "$(grep -c "^set	pictures-test1.tar	$(sum "$t/release/pictures-test1.tar")$" "$t/release/pictures.tsv")" 1
is "and each picture with its sha256" "$(grep -c '^file	' "$t/release/pictures.tsv")/$(grep -c "^file	rest.webp	$(sum "$t/x/rest.webp")$" "$t/release/pictures.tsv")" 6/1
cp "$t/release/pictures-test1.tar" "$t/first.tar"
pics pack "$t/in" "$t/release" test1
is "the same pictures make the same file" "$(sum "$t/release/pictures-test1.tar")" "$(sum "$t/first.tar")"
mkdir "$t/odd"; echo x > "$t/odd/notes.txt"
is "pack refuses a file that is no picture" "$(pics pack "$t/odd" "$t/o2" odd && echo made || grep -c 'no picture' "$t/out")" 1
mkdir "$t/lone"; cp "$t/in/ready.webp" "$t/lone/"
is "and a WebP with no JPEG for the book" "$(pics pack "$t/lone" "$t/o3" lone && echo made || grep -c 'has no JPEG beside it' "$t/out")" 1
is "and an ID with a slash" "$(pics pack "$t/in" "$t/o4" 'a/b' && echo made || grep -c 'an ID of' "$t/out")" 1

# An SVG with a PNG inside, as design/parts.tcl writes it: the PNG has noise, and far
# more than 200 KB. A printf of it passes the limit of one argument.
mkdir "$t/svgin" "$t/svgx"
convert -size 2200x1400 plasma:fractal -seed 3 "$t/inner.png"
{ printf '<svg xmlns="http://www.w3.org/2000/svg"><image width="1100" height="700" href="data:image/png;base64,'
  base64 < "$t/inner.png" | tr -d '\n'; printf '"/><text>Boat</text></svg>\n'; } > "$t/svgin/window-parts.svg"
pics pack "$t/svgin" "$t/svgout" svg1
is "an SVG goes into the set with its name" "$(tar -tf "$t/svgout/pictures-svg1.tar" | tr '\n' ' ')" "window-parts.svg "
tar -xf "$t/svgout/pictures-svg1.tar" -C "$t/svgx"
is "with at most 200 KB" "$(find "$t/svgx" -type f -size +200k | wc -l | tr -d ' ')" 0
is "a JPEG inside, for the book, and no PNG" "$(grep -c 'href="data:image/jpeg;base64,' "$t/svgx/window-parts.svg")/$(grep -c 'data:image/png' "$t/svgx/window-parts.svg")" 1/0
is "and the rest as it was" "$(grep -c '<image width="1100" height="700" href=.*"/><text>Boat</text></svg>$' "$t/svgx/window-parts.svg")" 1
awk '{ p = index($0, "data:image/jpeg;base64,"); r = substr($0, p + 23); print substr(r, 1, index(r, "\"") - 1) }' "$t/svgx/window-parts.svg" | base64 -d > "$t/inner.jpg"
is "a JPEG of 1500 wide" "$(identify -format '%m %w' "$t/inner.jpg")" "JPEG 1500"
mkdir "$t/svgbad"; echo '<svg xmlns="http://www.w3.org/2000/svg"><text>1</text></svg>' > "$t/svgbad/a.svg"
is "an SVG with no PNG inside: pack stops" "$(pics pack "$t/svgbad" "$t/o5" bad && echo made || grep -c 'needs one PNG inside' "$t/out")" 1

# The picture of a shared link: share.png of 1800 x 900 with noise, as guide.sh makes it.
mkdir "$t/sharein" "$t/sharex"
convert -size 1800x900 plasma:fractal -seed 5 "$t/sharein/share.png"
pics pack "$t/sharein" "$t/shareout" share1
is "share.png becomes share.jpg alone" "$(tar -tf "$t/shareout/pictures-share1.tar" | tr '\n' ' ')" "share.jpg "
tar -xf "$t/shareout/pictures-share1.tar" -C "$t/sharex"
is "a JPEG of 1280 x 640, as GitHub wants it" "$(identify -format '%m %wx%h' "$t/sharex/share.jpg")" "JPEG 1280x640"
is "with at most 200 KB" "$(find "$t/sharex" -type f -size +200k | wc -l | tr -d ' ')" 0

# ---- fetch ----
export PICTURES_LIST=$t/release/pictures.tsv
pics fetch
is "fetch puts each picture of the list into the folder" "$(ls "$t/img" | tr '\n' ' ')" "phone-menu.jpg phone-menu.webp ready.jpg ready.webp rest.jpg rest.webp "
is "the same bytes" "$(sum "$t/img/rest.jpg")" "$(sum "$t/x/rest.jpg")"
is "git ignores each picture of the set, and the file that says so" "$(grep -v '^#' "$t/img/.gitignore" | tr '\n' ' ')" "/.gitignore /phone-menu.jpg /phone-menu.webp /ready.jpg /ready.webp /rest.jpg /rest.webp "
is "and the set stays in the cache" "$(ls "$t/cache/lookout-pictures")" pictures-test1.tar
mv "$t/release/pictures-test1.tar" "$t/release/away"
pics fetch
is "a second fetch needs no release" "$(grep -c 'put 6 pictures' "$t/out")" 1
mv "$t/release/away" "$t/release/pictures-test1.tar"

# A set that somebody changed at the release: the folder stays as it was.
rm -rf "$t/cache" "$t/img"
printf 'x' >> "$t/release/pictures-test1.tar"
is "a changed set: fetch stops" "$(pics fetch && echo fetched || grep -c 'has the sha256' "$t/out")" 1
is "and puts no picture" "$(ls "$t/img" 2> /dev/null | wc -l | tr -d ' ')" 0
is "and keeps no copy" "$(ls "$t/cache/lookout-pictures" | wc -l | tr -d ' ')" 0
cp "$t/first.tar" "$t/release/pictures-test1.tar"

# A set with a picture that the list does not name, with the sum of the list right.
mkdir "$t/more"; cp "$t/x/"* "$t/more/"; echo x > "$t/more/extra.webp"
(cd "$t/more" && tar -cf "$t/release/pictures-more.tar" *)
sed "s/^set	.*/set	pictures-more.tar	$(sum "$t/release/pictures-more.tar")/" "$t/release/pictures.tsv" > "$t/more.tsv"
is "a set with another file: fetch stops" "$(PICTURES_LIST=$t/more.tsv pics fetch && echo fetched || grep -c 'other files than the list' "$t/out")" 1
# A picture of the set whose sum is not the one of the list.
sed "s/^file	rest.jpg	.*/file	rest.jpg	$(printf '0%.0s' $(seq 64))/" "$t/release/pictures.tsv" > "$t/wrong.tsv"
is "a picture with another sum: fetch stops" "$(PICTURES_LIST=$t/wrong.tsv pics fetch && echo fetched || grep -c 'rest.jpg has the sha256' "$t/out")" 1
is "and puts no picture" "$(ls "$t/img" 2> /dev/null | wc -l | tr -d ' ')" 0
sed "s/^set	pictures-test1.tar/set	..\/pictures-test1.tar/" "$t/release/pictures.tsv" > "$t/path.tsv"
is "a name of the list with a path: fetch stops" "$(PICTURES_LIST=$t/path.tsv pics fetch && echo fetched || grep -c 'with a path' "$t/out")" 1
grep -v '^set' "$t/release/pictures.tsv" > "$t/noset.tsv"
is "a list with no set: fetch stops" "$(PICTURES_LIST=$t/noset.tsv pics fetch && echo fetched || grep -c 'needs one line set' "$t/out")" 1

# ---- the charts ----
mkdir -p "$t/c/ENC_ROOT/US5MD1MC"; echo cell > "$t/c/ENC_ROOT/US5MD1MC/US5MD1MC.000"
(cd "$t/c" && zip -qr "$t/release/cells-maryland-2026-12-29.zip" ENC_ROOT)
CELLS=$t/release/cells-maryland-2026-12-29.zip pics pack "$t/in" "$t/release" test2
is "pack names the charts in the list" "$(grep -c "^cells	cells-maryland-2026-12-29.zip	$(sum "$t/release/cells-maryland-2026-12-29.zip")$" "$t/release/pictures.tsv")" 1
pics cells "$t/charts"
is "cells puts the charts of the list into the folder" "$(cat "$t/charts/ENC_ROOT/US5MD1MC/US5MD1MC.000")" cell
pics pack "$t/in" "$t/release" test3
is "a new set keeps the charts of the list of before" "$(grep -c '^cells	cells-maryland-2026-12-29.zip	' "$t/release/pictures.tsv")" 1

# The charts of a second state, for the film in San Francisco.
mkdir -p "$t/ca/ENC_ROOT/US5CA13M"; echo bay > "$t/ca/ENC_ROOT/US5CA13M/US5CA13M.000"
(cd "$t/ca" && zip -qr "$t/release/cells-california-2026-12-31.zip" ENC_ROOT)
CELLS=$t/release/cells-california-2026-12-31.zip pics pack "$t/in" "$t/release" test4
is "the charts of California join those of Maryland in the list" "$(grep '^cells' "$t/release/pictures.tsv" | cut -f1,2 | tr '\t\n' ': ')" "cells:cells-maryland-2026-12-29.zip cells-california:cells-california-2026-12-31.zip "
pics cells "$t/charts-ca" california
is "cells puts the charts of a state into the folder" "$(cat "$t/charts-ca/ENC_ROOT/US5CA13M/US5CA13M.000")" bay
pics cells "$t/charts-md"
is "and those of Maryland with no state" "$(ls "$t/charts-md/ENC_ROOT")" US5MD1MC
cp "$t/release/cells-maryland-2026-12-29.zip" "$t/release/cells-maryland-2027-01-05.zip"
CELLS=$t/release/cells-maryland-2027-01-05.zip pics pack "$t/in" "$t/release" test5
is "new charts of Maryland replace the old ones, and those of California stay" "$(grep '^cells' "$t/release/pictures.tsv" | cut -f2 | tr '\n' ' ')" "cells-maryland-2027-01-05.zip cells-california-2026-12-31.zip "
is "cells refuses a state with no charts" "$(pics cells "$t/charts-tx" texas && echo put || grep -c 'no charts for the state texas' "$t/out")" 1
cp "$t/release/cells-maryland-2026-12-29.zip" "$t/release/charts.zip"
is "pack refuses charts with a name of no state" "$(CELLS=$t/release/charts.zip pics pack "$t/in" "$t/o6" test6 && echo made || grep -c 'is no cells-STATE-DATE.zip' "$t/out")" 1
is "and makes no set then" "$(ls "$t/o6" 2> /dev/null | wc -l | tr -d ' ')" 0
exit $bad
