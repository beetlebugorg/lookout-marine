#!/bin/sh
# The app in a true window with two pixels for each point: a place, a pin, and
# "What is here?" are right far from the middle.
#     test/core/sharp.sh zig-out/bin/lookout CHART.pmtiles
# ZTK_SCALE=2 makes the same density with no display. This one goes through X11
# and the graphics card, as a person's screen does. It needs xvfb-run and xprop.
set -e
if [ "$1" != window ]; then
    exec xvfb-run -a -s "-noreset -screen 0 2600x1800x24" "$0" window "$@"
fi
here=$(cd "$(dirname "$0")" && pwd)
home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT
export HOME="$home" XDG_CONFIG_HOME="$home/config" XDG_DATA_HOME="$home/data"
unset ZTK_HEADLESS ZTK_SCALE WAYLAND_DISPLAY
# Without -noreset above, the server forgets this when xprop ends.
xprop -root -f RESOURCE_MANAGER 8s -set RESOURCE_MANAGER "$(printf 'Xft.dpi:\t192\n')"
"$2" "$here/sharp.tcl" "$3"
