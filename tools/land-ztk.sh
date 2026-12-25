#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Prints the path of the ztk program that runs the tests of the screens,
# and downloads it first when the cache has none. It is the release that
# ci.yml names with ZTK_VERSION and ZTK_SHA256, so the check screens of
# tools/land.tcl runs `ztk test` with the same program as CI.
#
#   sh tools/land-ztk.sh
#
# The cache is LOOKOUT_ZTK_CACHE (default ~/.cache/lookout-ztk), one folder
# for each version. Linux x86-64 only, as the lander runs there.
set -eu
top=$(cd "$(dirname "$0")/.." && pwd)
ci="$top/.github/workflows/ci.yml"
version=$(sed -n 's/^ *ZTK_VERSION: "\([^"]*\)".*/\1/p' "$ci" | head -1)
sum=$(sed -n 's/^ *ZTK_SHA256: "\([0-9a-f]\{64\}\)".*/\1/p' "$ci" | head -1)
[ -n "$version" ] && [ -n "$sum" ] || { echo "land-ztk: ci.yml names no ZTK_VERSION and ZTK_SHA256" >&2; exit 1; }
cache=${LOOKOUT_ZTK_CACHE:-$HOME/.cache/lookout-ztk}/$version
if [ ! -f "$cache/ok" ]; then
  # A new folder first, so a stopped download leaves no half program in
  # the cache.
  rm -rf "$cache.new"
  mkdir -p "$cache.new"
  curl -sSfL --retry 3 -o "$cache.new/ztk.tar.gz" \
    "https://github.com/beetlebugorg/ztk/releases/download/v$version/ztk-$version-x86_64-linux-gnu.tar.gz" >&2
  echo "$sum  $cache.new/ztk.tar.gz" | sha256sum -c - >&2
  (cd "$cache.new" && tar xf ztk.tar.gz)
  rm "$cache.new/ztk.tar.gz"
  touch "$cache.new/ok"
  rm -rf "$cache"
  mv "$cache.new" "$cache"
fi
z=$(find "$cache" -type f -name ztk | head -1)
[ -n "$z" ] || { echo "land-ztk: the release $version has no program ztk" >&2; exit 1; }
echo "$z"
