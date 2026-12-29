#!/bin/sh
# Charts that draw from the files of the office, with nothing prepared, the next
# start with the same switch, the same chart in a ZIP, and one with a damaged update:
#     test/core/fromfiles.sh zig-out/bin/lookout
set -eu
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/in" "$t/home" "$t/zip/ENC_ROOT/US5MD1MC"
cp "$(find "$here/../../../zig-pkg" -name US5MD1MC.000 | head -1)" "$t/in/"
cp "$t/in/US5MD1MC.000" "$t/zip/ENC_ROOT/US5MD1MC/"
echo "a text" | tee "$t/in/NOTE.TXT" > "$t/zip/ENC_ROOT/US5MD1MC/NOTE.TXT"
# A folder can have such a name too.
mkdir -p "$t/Library.zip"
echo "another text" > "$t/zip/ENC_ROOT/US5MD1MC/H#HE.TXT"
(cd "$t/zip" && python3 -m zipfile -c "$t/Library.zip/charts.zip" ENC_ROOT)
# An old Windows program writes the name HÖHE.TXT with one byte that is no UTF-8.
python3 -c 'import sys; p = sys.argv[1]; b = open(p, "rb").read(); open(p, "wb").write(b.replace(b"H#HE", b"H\xd6HE"))' "$t/Library.zip/charts.zip"
for step in first again zip; do
  HOME=$t/home XDG_CONFIG_HOME=$t/home/config XDG_DATA_HOME=$t/home/data ZTK_HEADLESS="${ZTK_HEADLESS-1}" "$1" "$here/fromfiles.tcl" "$t/in" $step "$t/Library.zip/charts.zip"
done
if find "$t/home" -name '*.pmtiles' | grep -q .; then echo "FAILED a chart was prepared"; exit 1; fi
# The same bytes as the `gap` of make-broken.tcl
mkdir -p "$t/gap/ENC_ROOT/US3CU1EF"
cp "$here/../../../test/cells/US3CU1EF.000" "$t/gap/ENC_ROOT/US3CU1EF/"
echo "This is a letter, and no chart." > "$t/gap/ENC_ROOT/US3CU1EF/US3CU1EF.001"
(cd "$t/gap" && python3 -m zipfile -c "$t/gap.zip" ENC_ROOT)
mkdir -p "$t/whole/ENC_ROOT/US3CU1EF"
cp "$t/gap/ENC_ROOT/US3CU1EF/US3CU1EF.000" "$t/whole/ENC_ROOT/US3CU1EF/"
(cd "$t/whole" && python3 -m zipfile -c "$t/gap.zip.whole" ENC_ROOT)
for from in gap gap.zip; do
  HOME=$t/$from.home XDG_CONFIG_HOME=$t/$from.home/config XDG_DATA_HOME=$t/$from.home/data ZTK_HEADLESS="${ZTK_HEADLESS-1}" "$1" "$here/lacking.tcl" "$t/$from"
done
if find "$t/home" "$t/gap.zip.home" -name '*.000' -o -name 'text-*' | grep -q .; then echo "FAILED a chart came out of its zip"; exit 1; fi
