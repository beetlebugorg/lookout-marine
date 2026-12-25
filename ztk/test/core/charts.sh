#!/bin/sh
# The page "Charts" with the real core, and the next start. It needs a screen, as
# the app gives a new chart 2 seconds to be in view, and with ZTK_HEADLESS=1 the
# clock jumps over that. With no
# -noreset the X server starts over between the two starts:
#     xvfb-run -s "-screen 0 1400x1000x24 -noreset" test/core/charts.sh zig-out/bin/lookout CHART.pmtiles
set -e
here=$(cd "$(dirname "$0")" && pwd)
home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT
export HOME="$home" XDG_CONFIG_HOME="$home/config" XDG_DATA_HOME="$home/data"
for step in first again; do "$1" "$here/charts.tcl" $step "$2"; done
