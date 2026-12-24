#!/bin/sh
# The app starts at the place where the person was, with the real core:
#     test/core/last.sh zig-out/bin/lookout CHART.pmtiles
# The first run finds one chart, goes to a place, and chooses Night.
set -e
here=$(cd "$(dirname "$0")" && pwd)
home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT
export HOME="$home" XDG_CONFIG_HOME="$home/config" XDG_DATA_HOME="$home/data" ZTK_HEADLESS="${ZTK_HEADLESS-1}"
for step in first again file; do "$1" "$here/last.tcl" $step "$2"; done
