#!/bin/sh
# Runs test/core/names.tcl on two charts that differ in
# their Japanese names alone, and which this makes. The
# system needs a font with Japanese letters.
#
#   test/core/names.sh zig-out/bin/lookout
set -eu
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
cell=$(find "$here/../../../zig-pkg" -name US5MD1MC.000 | head -1)
ZTK_HEADLESS=1 "$1" "$here/make-names.tcl" "$cell" "$t/NAMESA.000" アナポリス
ZTK_HEADLESS=1 "$1" "$here/make-names.tcl" "$cell" "$t/NAMESB.000" かきくけこ
HOME=$t XDG_CONFIG_HOME=$t/config XDG_DATA_HOME=$t/data APPDATA=$t ZTK_HEADLESS="${ZTK_HEADLESS-1}" "$1" "$here/names.tcl" "$t/NAMESA.000" "$t/NAMESB.000"
