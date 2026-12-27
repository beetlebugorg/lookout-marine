#!/bin/sh
# A disk that takes nothing, and a file of marks with one that does not read:
#     test/core/full.sh zig-out/bin/lookout
# A folder with the name of the new file stands for the full disk: each write fails.
set -e
here=$(cd "$(dirname "$0")" && pwd)
home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT
export HOME="$home" XDG_CONFIG_HOME="$home/config" XDG_DATA_HOME="$home/data" ZTK_HEADLESS="${ZTK_HEADLESS-1}"
for step in full again damaged; do "$1" "$here/full.tcl" $step "$home"; done
