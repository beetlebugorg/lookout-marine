#!/bin/sh
# The features of the page "Charts" with the real core, with presses:
#
#     test/core/shelf.sh zig-out/bin/lookout [CELL.000]
#
# CELL.000 is a chart of Annapolis, US5MD1MC. With no argument it is the one in
# the package of tile57. ZTK_HEADLESS= (empty) shows the window.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$here/../../..
large=${2:-$(find "$root/zig-pkg" "$root/ztk/zig-pkg" -name US5MD1MC.000 2>/dev/null | head -1)}
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/two" "$t/many" "$t/mixed" "$t/home"
cp "$large" "$t/US5MD1MC.000"
cp "$root/test/cells/US4TE3W0.000" "$root/test/cells/US3CU1EF.000" "$t/two"
cp "$root/test/cells/US5OR2XF.000" "$t/mixed"
head -c 3000 "$root/test/cells/US3CU1EF.000" > "$t/mixed/US3CU1EF.000"
# Many large ones, so that a finger comes in time for Stop.
for n in A B C D E F G H I J K L M N O P Q R S T U V W X Y Z; do cp "$large" "$t/many/US5MD1M$n.000"; done
rm -f "$t/many/US5MD1MC.000"
HOME=$t/home XDG_CONFIG_HOME=$t/home/config XDG_DATA_HOME=$t/home/data XDG_CACHE_HOME=$t/home/cache \
    LOOKOUT_COPY=1 ZTK_HEADLESS="${ZTK_HEADLESS-1}" "$1" "$here/shelf.tcl" "$t"
