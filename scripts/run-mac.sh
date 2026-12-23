#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Builds the ztk app on a Mac and starts it:
#     scripts/run-mac.sh ?CHART?
# CHART is a .pmtiles, a .000 cell or a zip of NOAA, or nothing for Annapolis.
#
# The core needs Zig 0.16 and the app needs Zig 0.17, so both must be there:
#     brew install zig zig@0.16 cmake
# It also needs the command line tools of Xcode. The first build takes about
# ten minutes, and the ones after it are much faster.
set -eu
[ $# -eq 0 ] || { [ -f "$1" ] || { echo "no chart $1" >&2; exit 1; }; set -- "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }
cd "$(dirname "$0")/.."
brew=$(command -v brew || echo /opt/homebrew/bin/brew)
has() { [ -x "$1" ] && case $("$1" version) in "$2"*) return 0;; esac; return 1; }
core=$("$brew" --prefix zig@0.16 2> /dev/null || :)/bin/zig
app=$("$brew" --prefix zig 2> /dev/null || :)/bin/zig
missing=
has "$core" 0.16 || missing="$missing zig@0.16"
has "$app" 0.17 || missing="$missing zig"
command -v cmake > /dev/null || missing="$missing cmake"
xcrun --show-sdk-path > /dev/null 2>&1 || { echo "First run: xcode-select --install" >&2; exit 1; }
[ -z "$missing" ] || { echo "First run: brew install$missing" >&2; exit 1; }
[ -f vendor/wamr-dist/lib/libvmlib.a ] || { echo "1 of 3: the runtime of the plugins"; PATH=$(dirname "$core"):$PATH scripts/build-wamr.sh macos; }
echo "2 of 3: the core"
# On the first run the build script must find all packages there.
PATH=$(dirname "$core"):$PATH "$core" build --fetch=all
PATH=$(dirname "$core"):$PATH "$core" build lib plugins -Doptimize=ReleaseFast -Dplugins=true
cp vendor/wamr-dist/lib/libvmlib.a zig-out/lib/
echo "3 of 3: the app"
cd ztk
"$app" build -Doptimize=fast
[ $# -gt 0 ] || set -- "$(find "$PWD/../zig-pkg" -name US5MD1MC.000 | head -1)"
exec zig-out/bin/lookout "$@"
