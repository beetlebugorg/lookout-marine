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
# VERSION is the version, such as 1.0.0-prebeta1, and BUILD the number of the build. With both
# of them, IPA=1 writes LookoutMarine.ipa for App Store Connect. That needs an identity "Apple
# Distribution" and a profile for App Store Connect. This script sends nothing to Apple.
#
# It needs Zig 0.17.1 (ZIG, or zig on the path): 0.17.0 cannot build for iOS. The app opens
# CHART at each start. Its identifier is the one of the old app, so it takes its place.
set -eu
chart=${1:+$(cd "$(dirname "$1")" && pwd)/$(basename "$1")}
[ -z "${PROFILE:-}" ] || PROFILE=$(cd "$(dirname "$PROFILE")" && pwd)/$(basename "$PROFILE")
zig=${ZIG:-zig}
cd "$(dirname "$0")/.."
top=$PWD

# The oldest iOS, as in the MinimumOSVersion that ztk writes.
if [ -n "${DEVICE:-}" ]; then sdk=iphoneos target=aarch64-ios.18.0 small=aarch64-ios
else sdk=iphonesimulator target=aarch64-ios.18.0-simulator small=aarch64-ios-simulator; fi
out=$top/zig-out/iphone
if [ -n "${IPA:-}" ]; then
  : "${DEVICE:?IPA needs DEVICE=1}" "${IDENTITY:?}" "${PROFILE:?}" "${VERSION:?}" "${BUILD:?}"
  [ -z "$chart" ] || { echo "A chart is for a try, and not for App Store Connect." >&2; exit 1; }
fi

sysroot=$(xcrun --sdk $sdk --show-sdk-path)
. scripts/chart-store.sh
"$zig" build -Doptimize=fast $store -Dtarget=$target --sysroot "$sysroot" "-Dsysroot=$sysroot" --prefix "$out/core"

set -- package -Dtarget=$small -Doptimize=fast "-Dcore=$out/core/lib" --prefix "$out"
[ -z "$chart" ] || set -- "$@" "-Dfirst=$chart"
[ -z "${IDENTITY:-}" ] || set -- "$@" "-Dios-identity=$IDENTITY"
[ -z "${PROFILE:-}" ] || set -- "$@" "-Dios-profile=$PROFILE"
[ -z "${VERSION:-}" ] || set -- "$@" "-Dversion=$VERSION"
[ -z "${BUILD:-}" ] || set -- "$@" "-Dversion-code=$BUILD"
[ -z "${IPA:-}" ] || set -- "$@" -Dios-ipa
cd ztk
"$zig" build "$@"

if [ -n "${IPA:-}" ]; then
  # What Apple reads. A ztk before --version-code for iOS writes the version in place of the number.
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  ditto -x -k "$out/LookoutMarine.ipa" "$work"
  info=$(echo "$work"/Payload/*.app)/Info.plist
  has() { /usr/libexec/PlistBuddy -c "Print :$1" "$info"; }
  [ "$(has CFBundleShortVersionString)" = "${VERSION%%-*}" ] || { echo "The app has the version $(has CFBundleShortVersionString), and not ${VERSION%%-*}." >&2; exit 1; }
  [ "$(has CFBundleVersion)" = "$BUILD" ] || { echo "The app has the build number $(has CFBundleVersion), and not $BUILD." >&2; exit 1; }
  codesign --verify --deep --strict "$(dirname "$info")"
  echo "$out/LookoutMarine.ipa"
  exit
fi
echo "$out/LookoutMarine.app"
[ -n "${DEVICE:-}" ] || echo "xcrun simctl install booted '$out/LookoutMarine.app' && xcrun simctl launch --console-pty booted org.beetlebug.lookout-marine"
