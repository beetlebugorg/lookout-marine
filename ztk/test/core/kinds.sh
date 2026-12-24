#!/bin/sh
# Each kind of file that a person adds, with the real core:
#     test/core/kinds.sh zig-out/bin/lookout US5MD1MC.pmtiles ?S101.000?
# No file of S-101 is in this repository. With the path of one it goes the same way.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$here/../../..
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir "$t/in"
buoy=$(python3 "$here/kinds.py" "$t/in" "$(find "$root/zig-pkg" -name US5MD1MC.000 | head -1)" "$root/test/cells")
python3 "$here/pictures.py" "$t/in"
cp "$2" "$t/in/ready.pmtiles"
if [ $# -gt 2 ]; then mkdir "$t/in/s101"; cp "$3" "$t/in/s101"; fi
sum() { find "$t/in" -type f | sort | xargs cksum; }
before=$(sum)
export HOME=$t/home XDG_CONFIG_HOME=$t/home/config XDG_DATA_HOME=$t/home/data ZTK_HEADLESS="${ZTK_HEADLESS-1}"
"$1" "$here/kinds.tcl" "$t/in" $buoy
if [ "$before" != "$(sum)" ]; then echo 'FAILED a file of the person changed'; exit 1; fi
echo 'ok the files of the person are the same'
