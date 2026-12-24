#!/bin/sh
# Starts close.tcl three times:
#     test/core/close.sh zig-out/bin/lookout CHART
set -eu
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
for start in first next last; do
    HOME=$t/home XDG_CONFIG_HOME=$t/home/config XDG_DATA_HOME=$t/home/data XDG_CACHE_HOME=$t/home/cache ZTK_HEADLESS="${ZTK_HEADLESS-1}" "$1" "$here/close.tcl" $start "$2"
done
