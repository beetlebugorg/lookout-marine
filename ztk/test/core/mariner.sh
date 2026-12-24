#!/bin/sh
# Runs test/core/mariner.tcl two times with one new folder for the home of the
# person: the second start must find the settings of the first.
#
#   test/core/mariner.sh zig-out/bin/lookout CHART.pmtiles
set -eu
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
for step in make again; do
  HOME=$t XDG_CONFIG_HOME=$t/config XDG_DATA_HOME=$t/data APPDATA=$t ZTK_HEADLESS="${ZTK_HEADLESS-1}" "$1" "$here/mariner.tcl" "$2" $step
done
