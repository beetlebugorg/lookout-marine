#!/bin/sh
# Files that are no charts, and damaged ones, with the real core:
#     test/core/broken.sh zig-out/bin/lookout US5MD1MC.pmtiles
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$here/../../..
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir "$t/in"
ZTK_HEADLESS=1 "$1" "$here/make-broken.tcl" "$t/in" "$root/test/cells/US3CU1EF.000" "$2"
sum() { find "$t/in" -type f | sort | xargs -d '\n' cksum; }
before=$(sum)
export HOME=$t/home XDG_CONFIG_HOME=$t/home/config XDG_DATA_HOME=$t/home/data ZTK_HEADLESS="${ZTK_HEADLESS-1}"
"$1" "$here/broken.tcl" "$t/in"
if [ "$before" != "$(sum)" ]; then echo 'FAILED a file of the person changed'; exit 1; fi
echo 'ok the files of the person are the same'
