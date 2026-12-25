#!/bin/sh
# The first start from the first page to a chart, with the real core:
#     test/core/setup.sh zig-out/bin/lookout CELL.000 ?ANOTHER.000 ...?
# The second start must not ask again, and has the chart.
set -e
here=$(cd "$(dirname "$0")" && pwd)
home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT
export HOME="$home" XDG_CONFIG_HOME="$home/config" XDG_DATA_HOME="$home/data" ZTK_HEADLESS="${ZTK_HEADLESS-1}"
app=$1
shift
mkdir "$home/cells"
cp "$@" "$home/cells"
for step in first again; do "$app" "$here/setup.tcl" $step "$home/cells"; done
