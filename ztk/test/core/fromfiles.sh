#!/bin/sh
# Charts that draw from the files of the office, with nothing prepared, and the
# next start with the same switch:
#     test/core/fromfiles.sh zig-out/bin/lookout
set -eu
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir "$t/in" "$t/home"
cp "$(find "$here/../../../zig-pkg" -name US5MD1MC.000 | head -1)" "$t/in/"
for step in first again; do
  HOME=$t/home XDG_CONFIG_HOME=$t/home/config XDG_DATA_HOME=$t/home/data ZTK_HEADLESS="${ZTK_HEADLESS-1}" "$1" "$here/fromfiles.tcl" "$t/in" $step
done
if find "$t/home" -name '*.pmtiles' | grep -q .; then echo "FAILED a chart was prepared"; exit 1; fi
