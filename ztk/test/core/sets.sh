#!/bin/sh
# Sets with a damaged file, a stop, and Remove, with the real core:
#     test/core/sets.sh zig-out/bin/lookout
set -eu
here=$(cd "$(dirname "$0")" && pwd)
cells=$here/../../../test/cells
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/mixed" "$t/many"
cp "$cells"/*.000 "$t/many"
# Many large ones, so that a stop comes in time: the core makes some at once.
large=$(find "$here/../../../zig-pkg" -name US5MD1MC.000 | head -1)
for n in A B C D E F G H I J K L M N O P Q R S T U; do cp "$large" "$t/many/US5MD1M$n.000"; done
cp "$cells/US4TE3W0.000" "$cells/US5OR2XF.000" "$t/mixed"
head -c 3000 "$cells/US3CU1EF.000" > "$t/mixed/US3CU1EF.000"
case $(uname) in
    Darwin) prepared="$t/home/Library/Application Support/Lookout/Charts" ;;
    *) prepared=$t/home/data/lookout-marine/charts ;;
esac
HOME=$t/home XDG_CONFIG_HOME=$t/home/config XDG_DATA_HOME=$t/home/data ZTK_HEADLESS="${ZTK_HEADLESS-1}" "$1" "$here/sets.tcl" "$t" "$prepared"
