#!/bin/sh
# Charts that draw from the files of the office, with nothing prepared, the next
# start with the same switch, and the same chart in a ZIP:
#     test/core/fromfiles.sh zig-out/bin/lookout
set -eu
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/in" "$t/home" "$t/zip/ENC_ROOT/US5MD1MC"
cp "$(find "$here/../../../zig-pkg" -name US5MD1MC.000 | head -1)" "$t/in/"
cp "$t/in/US5MD1MC.000" "$t/zip/ENC_ROOT/US5MD1MC/"
echo "a text" > "$t/zip/ENC_ROOT/US5MD1MC/NOTE.TXT"
(cd "$t/zip" && python3 -m zipfile -c "$t/charts.zip" ENC_ROOT)
for step in first again zip; do
  HOME=$t/home XDG_CONFIG_HOME=$t/home/config XDG_DATA_HOME=$t/home/data ZTK_HEADLESS="${ZTK_HEADLESS-1}" "$1" "$here/fromfiles.tcl" "$t/in" $step "$t/charts.zip"
done
if find "$t/home" -name '*.pmtiles' | grep -q .; then echo "FAILED a chart was prepared"; exit 1; fi
if ! find "$t/home" -name NOTE.TXT | grep -q .; then echo "FAILED the text of a chart stayed in the zip"; exit 1; fi
