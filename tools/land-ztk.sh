#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Prints the path of the ztk program that runs the tests of the screens,
# and builds it first when the cache has none. As in ci.yml, it is the
# ztk of the commit that ztk/build.zig.zon names, so the tests and the app
# have one ztk.
#
#   sh tools/land-ztk.sh
#
# The cache is LOOKOUT_ZTK_CACHE (default ~/.cache/lookout-ztk), with one
# folder for each package folder ztk/zig-pkg/ztk-*: its name has the hash,
# so a new pin builds a new program and the old one stays. ZIG is the
# program zig (default zig).
set -eu
zig=${ZIG:-zig}
top=$(cd "$(dirname "$0")/.." && pwd)
(cd "$top/ztk" && "$zig" build --fetch=all > /dev/null)
pkg=$(ls -d "$top"/ztk/zig-pkg/ztk-*/ 2> /dev/null | head -1)
[ -n "$pkg" ] || { echo "land-ztk: ztk/zig-pkg has no folder ztk-*" >&2; exit 1; }
cache=${LOOKOUT_ZTK_CACHE:-$HOME/.cache/lookout-ztk}/$(basename "$pkg")
if [ ! -f "$cache/ok" ]; then
  # A new folder first, so a stopped build leaves no half program in the
  # cache.
  rm -rf "$cache.new"
  (cd "$pkg" && { "$zig" build --fetch=all || "$zig" build --fetch=all; } > /dev/null &&
    "$zig" build -Doptimize=debug --prefix "$cache.new") >&2
  touch "$cache.new/ok"
  rm -rf "$cache"
  mv "$cache.new" "$cache"
fi
[ -x "$cache/bin/ztk" ] || { echo "land-ztk: the build of $(basename "$pkg") made no bin/ztk" >&2; exit 1; }
echo "$cache/bin/ztk"
