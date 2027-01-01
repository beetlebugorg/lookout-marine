#!/bin/sh
# Builds the chart program of ztk/chart for a Raspberry Pi, on another
# machine: LookoutChart-VERSION-raspberry-pi.tar.xz in the folder of the
# checkout. The build of a Pi itself needs more memory than most have:
# ztk/chart alone took 9 GB.
#
#   sh scripts/package-raspberry-pi.sh VERSION [CHART.pmtiles]
#
# It needs Zig 0.17 (ZIG, or zig on the path). The program runs on a Pi 4 and later with a
# 64-bit system of glibc 2.36 or later (Raspberry Pi OS 12). It has libpng,
# libwebp, and zlib in it, and takes Vulkan from the system.
set -eu
version=${1:?usage: sh scripts/package-raspberry-pi.sh VERSION [CHART.pmtiles]}
chart=${2:+$(cd "$(dirname "$2")" && pwd)/$(basename "$2")}
zig=${ZIG:-zig}
top=$(cd "$(dirname "$0")/.." && pwd)
cd "$top"

libs=$top/zig-out/pi-libs
sh scripts/linux-arm64-libs.sh "$libs"

pi='-Dtarget=aarch64-linux-gnu.2.36 -Dcpu=cortex_a72-aes-sha2'
. "$top/scripts/chart-store.sh"
"$zig" build lib $pi -Doptimize=fast $store --search-prefix "$libs/usr" --prefix "$top/zig-out/pi"
# The app, and the small program that measures the chart.
for part in ztk ztk/chart; do
  cd "$top/$part"
  "$zig" build $pi -Doptimize=fast "-Dcore=$top/zig-out/pi/lib" "-Dversion=$version" --search-prefix "$libs/usr" --prefix "$top/zig-out/pi"
done

name=LookoutChart-$version-raspberry-pi
out=$top/zig-out/$name
rm -rf "$out"
mkdir -p "$out"
cp "$top/zig-out/pi/bin/lookout" "$top/zig-out/pi/bin/lookout-chart" "$out/"
cp -R "$top/zig-out/pi/bin/app" "$out/app"
# The debug data is three quarters of the program. The objcopy of Zig 0.17
# cannot remove it, and the strip of macOS reads no Linux program.
for strip in llvm-strip aarch64-linux-gnu-strip; do
  if command -v $strip > /dev/null; then $strip -g "$out/lookout" "$out/lookout-chart"; break; fi
done
cp "$top/ztk/chart/bench-pi.sh" "$out/bench.sh"
cp "$top/ztk/chart/start-pi.sh" "$out/start.sh"
[ -z "$chart" ] || cp "$chart" "$out/chart.pmtiles"
tar -cJf "$top/$name.tar.xz" -C "$top/zig-out" "$name"
echo "$top/$name.tar.xz"
