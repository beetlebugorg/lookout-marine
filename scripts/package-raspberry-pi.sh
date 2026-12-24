#!/bin/sh
# Builds the chart program of ztk/chart for a Raspberry Pi, on another
# machine: LookoutChart-VERSION-raspberry-pi.tar.xz in the folder of the
# checkout. The build of a Pi itself needs more memory than most have:
# ztk/chart alone took 9 GB.
#
#   ZIG16=... ZIG17=... sh scripts/package-raspberry-pi.sh VERSION [CHART.pmtiles]
#
# The core builds with Zig 0.16 (ZIG16) and ztk/chart with Zig 0.17
# (ZIG17); both default to zig. The program runs on a Pi 4 and later with a
# 64-bit system of glibc 2.36 or later (Raspberry Pi OS 12). It has libpng,
# libwebp, and zlib in it, and takes Vulkan from the system.
#
# The libraries to link are the arm64 packages of Ubuntu 24.04, with the
# hashes that its archive gave on 2026-12-23. curl fetches them once.
set -eu
version=${1:?usage: sh scripts/package-raspberry-pi.sh VERSION [CHART.pmtiles]}
chart=${2:+$(cd "$(dirname "$2")" && pwd)/$(basename "$2")}
z16=${ZIG16:-zig}
z17=${ZIG17:-zig}
top=$(cd "$(dirname "$0")/.." && pwd)
cd "$top"

libs=$top/zig-out/pi-libs
mkdir -p "$libs/deb"
sum() { if command -v sha256sum > /dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d ' ' -f 1; }
while read -r path hash; do
  deb=$libs/deb/$(basename "$path")
  [ -f "$deb" ] || curl -sSf -o "$deb" "http://ports.ubuntu.com/ubuntu-ports/$path"
  [ "$(sum "$deb")" = "$hash" ] || { echo "$deb has another hash than $hash" >&2; exit 1; }
  # The tar of macOS reads a .deb. That of Linux does not, and dpkg-deb does.
  if command -v dpkg-deb > /dev/null; then dpkg-deb -x "$deb" "$libs"
  else tar -xOf "$deb" 'data.tar*' | tar -xf - -C "$libs"; fi
done << 'END'
pool/main/libp/libpng1.6/libpng-dev_1.6.43-5build1_arm64.deb 7dc3a86050310ef00d7d631ee8072f92c6a9f8c1f523fbb0e71ea39dec7c5bac
pool/main/libp/libpng1.6/libpng16-16t64_1.6.43-5build1_arm64.deb 5c13f372e60f1e183f3c9426dee24a0dbecaaee762d3a12d9cbe6296b40e5801
pool/main/libw/libwebp/libsharpyuv0_1.3.2-0.4build3_arm64.deb 6c43a11b85602d88ab1886c9e703a9f1667e159f686ffd7ec510914771bce03f
pool/main/v/vulkan-loader/libvulkan-dev_1.3.275.0-1build1_arm64.deb 0a56e9e45fa086fd5959d5fe3d55a32c959048a9ff92cb79a364aad43fdf1e7b
pool/main/v/vulkan-loader/libvulkan1_1.3.275.0-1build1_arm64.deb 9459488a53ead304d00587c874f9b31d56d59c9aeae5c46b6f78801a89d53e63
pool/main/libw/libwebp/libwebp-dev_1.3.2-0.4build3_arm64.deb 2eb368f974b4fda1301213737cdbe7bb53d33a8e8f2eb1ed42fbf972a9c04f4f
pool/main/libw/libwebp/libwebp7_1.3.2-0.4build3_arm64.deb 528e8ceaeb592c368288a78255bb6eb257d94a4b0dec4187b594537cdfee96aa
pool/main/z/zlib/zlib1g_1.3.dfsg-3.1ubuntu2_arm64.deb 66aaebb68401a88b4f70a5f48e1a516b611fdcaae15208d8aee677c556d2cf01
pool/main/z/zlib/zlib1g-dev_1.3.dfsg-3.1ubuntu2_arm64.deb 3ca97d064a8f3dbe3fed05b6132ba0890237d26fae16060c1fb8ea22c2a846e9
END
# Zig looks in lib only, and Ubuntu has a folder for each kind of machine.
for f in "$libs"/usr/lib/aarch64-linux-gnu/*.a "$libs"/usr/lib/aarch64-linux-gnu/libvulkan.so; do
  ln -sf "aarch64-linux-gnu/$(basename "$f")" "$libs/usr/lib/"
done

pi='-Dtarget=aarch64-linux-gnu.2.36 -Dcpu=cortex_a72'
# The runtime of the plugins, once. It finds zig by its name.
[ -f vendor/wamr-dist-linux-arm64/lib/libvmlib.a ] || PATH=$(dirname "$(command -v "$z16")"):$PATH bash scripts/build-wamr.sh linux-arm64
"$z16" build lib $pi -Doptimize=ReleaseFast -Dplugins=true --search-prefix "$libs/usr" --prefix "$top/zig-out/pi"
[ -f "$top/zig-out/pi/lib/libvmlib.a" ] || cp vendor/wamr-dist-linux-arm64/lib/libvmlib.a "$top/zig-out/pi/lib/"
# The plugins are wasm, so they are the same on each system.
"$z16" build plugins -Doptimize=ReleaseFast
# The app with its plugins, and the small program that measures the chart.
for part in ztk ztk/chart; do
  cd "$top/$part"
  "$z17" build $pi -Doptimize=fast -Dplugins=true "-Dcore=$top/zig-out/pi/lib" --search-prefix "$libs/usr" --prefix "$top/zig-out/pi"
done

name=LookoutChart-$version-raspberry-pi
out=$top/zig-out/$name
rm -rf "$out"
mkdir -p "$out"
cp "$top/zig-out/pi/bin/lookout" "$top/zig-out/pi/bin/lookout-chart" "$out/"
cp -R "$top/zig-out/pi/bin/app" "$out/app"
cp -R "$top/zig-out/pi/bin/plugins" "$out/plugins"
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
