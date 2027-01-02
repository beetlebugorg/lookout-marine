#!/bin/bash
# Builds the Flatpak of Lookout from the archive of scripts/package-linux.sh:
#
#   LookoutMarine-VERSION-linux-ARCH.flatpak
#
#   scripts/package-flatpak.sh VERSION
#
# It needs flatpak-builder, and org.freedesktop.Platform and Sdk of the version
# in ztk/linux/org.beetlebug.LookoutMarine.yml from Flathub. Nothing needs root.
set -euo pipefail
version=${1:?usage: scripts/package-flatpak.sh VERSION}
top=$(cd "$(dirname "$0")/.." && pwd)
arch=$(uname -m)
tar=$top/LookoutMarine-$version-linux-$arch.tar.gz
[ -f "$tar" ] || { echo "first: scripts/package-linux.sh $version" >&2; exit 1; }
id=org.beetlebug.LookoutMarine
out=$top/zig-out/flatpak
rm -rf "$out"
mkdir -p "$out"
cp "$top/ztk/linux/$id.yml" "$top/ztk/linux/$id.metainfo.xml" "$out/"
cp "$tar" "$out/lookout-marine.tar.gz"
# `flatpak list` and the software centers take the version from here. A version with a
# dash comes before the one without it only with a tilde, as in the .deb.
day=$(git -C "$top" log -1 --format=%cd --date=format:%Y-%m-%d)
sed -i "s|^  <content_rating|  <releases><release version=\"${version/-/\~}\" date=\"$day\"/></releases>\n&|" "$out/$id.metainfo.xml"
grep -q '<release version' "$out/$id.metainfo.xml" || { echo "the version did not get into $id.metainfo.xml" >&2; exit 1; }
cd "$out"
flatpak-builder --force-clean --disable-rofiles-fuse --repo=repo build "$id.yml"
flatpak build-bundle --runtime-repo=https://dl.flathub.org/repo/flathub.flatpakrepo \
  repo "$top/LookoutMarine-$version-linux-$arch.flatpak" "$id"
echo "$top/LookoutMarine-$version-linux-$arch.flatpak"
