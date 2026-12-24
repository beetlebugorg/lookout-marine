#!/bin/sh
# Builds Lookout Marine with ztk for an iPhone and an iPad:
# LookoutMarine.app in zig-out/iphone. Only a Mac with Xcode can do it.
#
#   sh scripts/package-iphone.sh [CHART.pmtiles]
#
# With no more words the app is for the simulator. For a device:
#
#   DEVICE=1 IDENTITY='Apple Development: ...' PROFILE=FILE.mobileprovision sh scripts/package-iphone.sh
#
# It needs Zig 0.17 (ZIG, or zig on the path). The app opens CHART at each start. Its identifier is not the
# one of the old app, so a phone can have both.
set -eu
chart=${1:+$(cd "$(dirname "$1")" && pwd)/$(basename "$1")}
zig=${ZIG:-zig}
cd "$(dirname "$0")/.."
top=$PWD

if [ -n "${DEVICE:-}" ]; then sdk=iphoneos target=aarch64-ios.26.0 wamr=ios small=aarch64-ios
else sdk=iphonesimulator target=aarch64-ios.26.0-simulator wamr=iossim small=aarch64-ios-simulator; fi
out=$top/zig-out/iphone

scripts/build-wamr.sh $wamr
sysroot=$(xcrun --sdk $sdk --show-sdk-path)
"$zig" build -Doptimize=fast -Dplugins=true -Dtarget=$target --sysroot "$sysroot" "-Dsysroot=$sysroot" --prefix "$out/core"
"$zig" build plugins

set -- package -Dtarget=$small -Doptimize=fast "-Dcore=$out/core/lib" --prefix "$out"
[ -z "$chart" ] || set -- "$@" "-Dfirst=$chart"
[ -z "${IDENTITY:-}" ] || set -- "$@" "-Dios-identity=$IDENTITY"
[ -z "${PROFILE:-}" ] || set -- "$@" "-Dios-profile=$PROFILE"
cd ztk
"$zig" build "$@"

echo "$out/LookoutMarine.app"
[ -n "${DEVICE:-}" ] || echo "xcrun simctl install booted '$out/LookoutMarine.app' && xcrun simctl launch --console-pty booted org.beetlebug.lookout-marine.preview"
