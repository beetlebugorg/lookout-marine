#!/bin/sh
# Builds the new Lookout Marine and starts it, on a Mac:
#
#   sh scripts/try-on-a-mac.sh mac [CHART ...]
#   sh scripts/try-on-a-mac.sh iphone [CHART.pmtiles]      in the simulator, with Xcode
#   DEVICE=NAME sh scripts/try-on-a-mac.sh iphone [CHART.pmtiles]     on your own iPhone or iPad
#
# NAME is the name of the device in Xcode. The keychain must have your identity
# of Apple, and Xcode a profile for the device: scripts/signing-of-iphone.py
# finds both.
#
# It gets Zig 0.16 for the core and Zig 0.17 for the app from ziglang.org into
# zig-out/tools, unless ZIG16 and ZIG17 name them. The first build takes many
# minutes, and the next ones are short.
set -eu
what=${1:-}
case $what in mac | iphone) shift ;; *) sed -n '2,6p' "$0" | cut -c3-; exit 2 ;; esac
[ "$(uname)" = Darwin ] || { echo "This script needs a Mac." >&2; exit 1; }
command -v cmake > /dev/null || { echo "The plugins need cmake: brew install cmake" >&2; exit 1; }
if [ $what = iphone ]; then
  xcrun --sdk iphonesimulator --show-sdk-path > /dev/null 2>&1 || { echo "The iPhone needs Xcode with its iOS platform, and: sudo xcode-select -s /Applications/Xcode.app" >&2; exit 1; }
  if [ -n "${DEVICE:-}" ]; then
    # Before the long build: what is missing shows at once.
    signing=$(python3 "$(dirname "$0")/signing-of-iphone.py" "$DEVICE" org.beetlebug.lookout-marine.preview)
    udid=$(echo "$signing" | sed -n 1p) IDENTITY=$(echo "$signing" | sed -n 2p) PROFILE=$(echo "$signing" | sed -n 3p)
    export DEVICE IDENTITY PROFILE
  fi
fi

# A chart can have a path from the folder of the person.
here=$PWD
n=$#
while [ "$n" -gt 0 ]; do
  f=$1; shift; n=$((n - 1))
  case $f in /*) ;; *) f=$here/$f ;; esac
  [ -e "$f" ] || { echo "There is no chart $f" >&2; exit 1; }
  set -- "$@" "$f"
done
cd "$(dirname "$0")/.."
top=$PWD

case $(uname -m) in arm64) cpu=aarch64 ;; *) cpu=x86_64 ;; esac
zig() {
  name=zig-$cpu-macos-$1
  if [ ! -x "$top/zig-out/tools/$name/zig" ]; then
    echo "Zig $1 comes from ziglang.org" >&2
    mkdir -p "$top/zig-out/tools"
    curl -fL "https://ziglang.org/download/$1/$name.tar.xz" -o "$top/zig-out/tools/$name.tar.xz" >&2
    # The numbers are from https://ziglang.org/download/index.json.
    case $1-$cpu in
      0.16.0-aarch64) sum=b23d70deaa879b5c2d486ed3316f7eaa53e84acf6fc9cc747de152450d401489 ;;
      0.16.0-x86_64) sum=0387557ed1877bc6a2e1802c8391953baddba76081876301c522f52977b52ba7 ;;
      0.17.0-aarch64) sum=b607e9b9234790a008116ae5bdb71c6243b84b9fb42a53a9e70fde41c06c536a ;;
      0.17.0-x86_64) sum=4f9a1c5269aa17ebda5e6d3c2b89d6cbf36f7d2b22a0306e9ab98f25f95529c6 ;;
    esac
    echo "$sum  $top/zig-out/tools/$name.tar.xz" | shasum -a 256 -c - >&2 || { rm "$top/zig-out/tools/$name.tar.xz"; echo "The file of Zig $1 is not the one of its authors" >&2; exit 1; }
    tar -xf "$top/zig-out/tools/$name.tar.xz" -C "$top/zig-out/tools"
  fi
  echo "$top/zig-out/tools/$name/zig"
}
ZIG16=${ZIG16:-$(zig 0.16.0)}
ZIG17=${ZIG17:-$(zig 0.17.0)}
export ZIG16 ZIG17
# scripts/build-wamr.sh finds zig by its name.
PATH=$(dirname "$ZIG16"):$PATH
# Zig compiles the build file of a tile57 or a charttable beside this folder,
# also when the pinned one is used. The core needs Zig 0.16, and a neighbour for
# a newer Zig stops it. Then all is built in a copy with no neighbours.
for near in ../tile57 ../charttable; do
  if [ -f $near/build.zig.zon ] && ! grep -q 'minimum_zig_version = "0\.1[0-6]\.' $near/build.zig.zon; then
    copy=$top/zig-out/alone/lookout
    echo "$near needs a newer Zig than the core, so this builds in $copy, from your last commit" >&2
    if [ -e "$copy/.git" ]; then git -C "$copy" checkout -q --detach "$(git rev-parse HEAD)"; else
      git worktree prune
      git worktree add -q --detach "$copy" HEAD
    fi
    exec sh "$copy/scripts/try-on-a-mac.sh" $what "$@"
  fi
done
# All packages first. Else the first build prints "invalid option: -Dcpu" for a
# package that it does not have yet, and then goes on.
"$ZIG16" build --fetch=all

if [ $what = iphone ]; then
  sh scripts/package-iphone.sh "$@"
  app=$top/zig-out/iphone/LookoutMarine.app
  if [ -n "${DEVICE:-}" ]; then
    xcrun devicectl device install app --device "$udid" "$app"
    exec xcrun devicectl device process launch --console --device "$udid" org.beetlebug.lookout-marine.preview
  fi
  xcrun simctl list devices booted | grep -q Booted || {
    phone=$(xcrun simctl list devices available | sed -n 's/^ *iPhone.*(\([0-9A-F-]\{36\}\)).*/\1/p' | tail -1)
    [ -n "$phone" ] || { echo "Xcode has no iPhone for its simulator: Xcode, Settings, Components" >&2; exit 1; }
    xcrun simctl bootstatus "$phone" -b
  }
  open -a Simulator
  xcrun simctl install booted "$app"
  exec xcrun simctl launch --console-pty booted org.beetlebug.lookout-marine.preview
fi

scripts/build-wamr.sh macos
"$ZIG16" build lib plugins -Doptimize=ReleaseFast -Dplugins=true
# The build of the core does not copy this one on a Mac.
cp vendor/wamr-dist/lib/libvmlib.a zig-out/lib/
(cd ztk && "$ZIG17" build -Doptimize=fast)
exec ztk/zig-out/bin/lookout "$@"
