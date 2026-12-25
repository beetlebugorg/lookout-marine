#!/bin/sh
# The pictures under the chart with the real core and a chart of Annapolis:
#     test/core/pictures.sh zig-out/bin/lookout US5MD1MC.pmtiles
set -eu
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
ZTK_HEADLESS=1 "$1" "$here/make-pictures.tcl" "$t"
before=$(cd "$t" && cksum folder/* sheet.kap)
export HOME=$t/home XDG_CONFIG_HOME=$t/home/config XDG_DATA_HOME=$t/home/data ZTK_HEADLESS="${ZTK_HEADLESS-1}"
for step in add again gone; do "$1" "$here/pictures.tcl" $step "$t" "$2"; done
if [ "$before" != "$(cd "$t" && cksum folder/* sheet.kap)" ]; then echo 'FAILED a file of the person changed'; exit 1; fi
echo 'ok the files of the person are the same'
