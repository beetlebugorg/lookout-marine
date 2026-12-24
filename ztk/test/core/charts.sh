#!/bin/sh
# The page "Charts" with the real core, and the next start:
#     test/core/charts.sh zig-out/bin/lookout CHART.pmtiles
set -e
here=$(cd "$(dirname "$0")" && pwd)
home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT
export HOME="$home" XDG_CONFIG_HOME="$home/config" XDG_DATA_HOME="$home/data" ZTK_HEADLESS="${ZTK_HEADLESS-1}"
for step in first again; do "$1" "$here/charts.tcl" $step "$2"; done
