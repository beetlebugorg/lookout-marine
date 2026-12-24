#!/bin/sh
# The menu of the chart, the marks, and the report with the real core, and the
# next starts:
#     test/core/marks.sh zig-out/bin/lookout CHART.pmtiles
set -e
here=$(cd "$(dirname "$0")" && pwd)
home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT
export HOME="$home" XDG_CONFIG_HOME="$home/config" XDG_DATA_HOME="$home/data" ZTK_HEADLESS="${ZTK_HEADLESS-1}"
for step in drop rename remove none; do "$1" "$here/marks.tcl" $step "$2"; done
