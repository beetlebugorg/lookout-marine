#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: MIT
#
# The fast loop of the program on x86_64 Linux: builds the core one time, then
# keeps the compiler awake in ztk/ and builds zig-out/bin/lookout again at each
# saved change of ztk/src/, in about a second. Ctrl+C stops it.
#
#   sh scripts/loop.sh [OPTION ...]     the options go to zig build in ztk/
#
# The core is built without WebP, as the incremental linker of Zig loads libwebp
# from the core and from ztk both. So online elevation tiles in WebP do not draw.
# `zig build lib plugins` afterwards gives the core with WebP again.
set -eu
case $(uname -s)-$(uname -m) in
  Linux-x86_64) ;;
  *) echo "loop.sh: Zig 0.17 compiles incrementally only on x86_64 Linux" >&2; exit 2;;
esac
cd "$(dirname "$0")/.."
zig build lib plugins -Dwebp=false
cd ztk
exec zig build --watch -Dloop "$@"
