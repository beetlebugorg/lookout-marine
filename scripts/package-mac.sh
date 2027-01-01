#!/bin/sh
# Builds the dmg of the ztk app for a Mac with Apple silicon:
# LookoutMarine-VERSION-macos-arm64.dmg in the folder of the checkout.
#
#   sh scripts/package-mac.sh VERSION ?BUILD?
#
# It needs Xcode and Zig 0.17: ZIG, or the one that try-on-a-mac.sh got, or zig on
# the path. BUILD is the number of the build (default 1).
#
# With nothing more, the app has an ad hoc signature: it runs on the Mac that
# built it. A release also needs a "Developer ID Application" identity in an
# open keychain, and a key of App Store Connect for the notary of Apple:
#
#   APPLE_TEAM_ID     the ten characters of the team
#   NOTARY_KEY_FILE   the path of AuthKey_ID.p8
#   NOTARY_KEY_ID     the id of that key
#   NOTARY_ISSUER_ID  the issuer on the page of the keys
#
# The app and the dmg each carry the answer of the notary, so both open with no
# network, as on a boat.
set -eu
version=${1:?usage: sh scripts/package-mac.sh VERSION ?BUILD?}
build=${2:-1}
[ "$(uname -sm)" = "Darwin arm64" ] || { echo "This script needs a Mac with Apple silicon." >&2; exit 1; }
if [ -n "${APPLE_TEAM_ID:-}" ]; then
  : "${NOTARY_KEY_FILE:?}" "${NOTARY_KEY_ID:?}" "${NOTARY_ISSUER_ID:?}"
fi
cd "$(dirname "$0")/.."
top=$PWD
zig=${ZIG:-$top/zig-out/tools/zig-aarch64-macos-0.17.0/zig}
[ -n "${ZIG:-}" ] || [ -x "$zig" ] || zig=zig
work=$top/zig-out/mac
oldest=15.0
app=$work/LookoutMarine.app
dmg=$top/LookoutMarine-$version-macos-arm64.dmg

echo "==> build $version"
# On the first run the build script must find all packages there.
"$zig" build --fetch=all
# With no target Zig builds for the macOS of this computer, and the app starts on
# no older one. The core needs the SDK by name then, and ztk finds it alone.
target=aarch64-macos.$oldest
sdk=$(xcrun --sdk macosx --show-sdk-path)
. "$top/scripts/chart-store.sh"
"$zig" build lib -Doptimize=fast $store -Dtarget=$target --sysroot "$sdk" "-Dsysroot=$sdk"
(cd ztk && "$zig" build -Doptimize=fast -Dtarget=$target "-Dversion=$version")

echo "==> $app"
rm -rf "$work"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
program=$app/Contents/MacOS/LookoutMarine
cp ztk/zig-out/bin/lookout "$program"
# The build of the app has just written the plugins into ztk/app/guests.
cp -R ztk/app "$app/Contents/Resources/app"
cp vendor/licenses/licenses.json "$app/Contents/Resources/app/licenses.json"
cp -R assets/icons/LookoutMarine.iconset "$work/AppIcon.iconset"
iconutil -c icns -o "$app/Contents/Resources/AppIcon.icns" "$work/AppIcon.iconset"
# The program itself says which macOS it needs.
needs=$(otool -l "$program" | awk '$1 == "minos" { print $2; exit }')
[ "$needs" = "$oldest" ] || { echo "The program needs macOS $needs, and not $oldest." >&2; exit 1; }
# Apple takes only numbers, so 1.0.0-alpha1 is 1.0.0 there. The page About has it all.
sed -e "s/SHORT_VERSION/${version%%-*}/" -e "s/BUILD_NUMBER/$build/" -e "s/OLDEST_MACOS/$oldest/" ztk/mac.plist > "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
# A library of Homebrew is on no other Mac.
if otool -L "$program" | grep -E '/opt/homebrew|/usr/local'; then
  echo "The program needs a library that macOS does not have." >&2
  exit 1
fi

sign() { # FILE ?OPTION ...?
  file=$1; shift
  if [ -n "${APPLE_TEAM_ID:-}" ]; then
    codesign --force --timestamp --sign "Developer ID Application" "$@" "$file"
  else
    codesign --force --sign - "$@" "$file"
  fi
}

# Sends one file to Apple and waits. The exit code does not have the answer, so
# it is read from the text. After a no, the log of Apple says why.
notarize() {
  out=$(xcrun notarytool submit "$1" --key "$NOTARY_KEY_FILE" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID" --wait --output-format json)
  id=$(echo "$out" | plutil -extract id raw -o - -)
  status=$(echo "$out" | plutil -extract status raw -o - -)
  echo "notary: $(basename "$1"): $status ($id)"
  [ "$status" = Accepted ] || {
    xcrun notarytool log "$id" --key "$NOTARY_KEY_FILE" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID" >&2
    exit 1
  }
}

echo "==> sign"
sign "$app" --options runtime --entitlements ztk/mac.entitlements
codesign --verify --strict --deep --verbose=2 "$app"
if [ -n "${APPLE_TEAM_ID:-}" ]; then
  codesign -d --verbose=2 "$app" 2>&1 | grep -q "TeamIdentifier=$APPLE_TEAM_ID" || { echo "The signature is not one of this team." >&2; exit 1; }
  ditto -c -k --keepParent "$app" "$work/app.zip"
  notarize "$work/app.zip"
  xcrun stapler staple "$app"
fi

echo "==> $dmg"
mkdir "$work/dmg"
ditto "$app" "$work/dmg/LookoutMarine.app"
ln -s /Applications "$work/dmg/Applications"
rm -f "$dmg"
# On a busy machine hdiutil sometimes cannot let go of its own image. So three
# tries, and not a lost answer of the notary.
n=1
until hdiutil create -volname "Lookout Marine" -srcfolder "$work/dmg" -format UDZO -ov "$dmg"; do
  [ $n -lt 3 ] || exit 1
  n=$((n + 1))
  sleep 5
done
if [ -n "${APPLE_TEAM_ID:-}" ]; then
  sign "$dmg"
  notarize "$dmg"
  xcrun stapler staple "$dmg"
  spctl --assess --type execute -v "$app"
fi
echo "$dmg"
