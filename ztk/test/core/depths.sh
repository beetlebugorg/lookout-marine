#!/bin/sh
# The page "Your boat" with the rules of the real core:
#     test/core/depths.sh zig-out/bin/lookout
# The first run types a boat, and the second start must have it.
set -e
here=$(cd "$(dirname "$0")" && pwd)
home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT
export HOME="$home" XDG_CONFIG_HOME="$home/config" XDG_DATA_HOME="$home/data" ZTK_HEADLESS="${ZTK_HEADLESS-1}"
for step in first again; do "$1" "$here/depths.tcl" $step ${2:+"$2"}; done
