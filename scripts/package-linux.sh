#!/bin/bash
# Builds the packages of the new app (ztk/) for Linux, in the folder of the
# checkout:
#
#   LookoutMarine-VERSION-linux-ARCH.tar.gz   a folder usr, for each system
#   lookout-marine_VERSION_ARCH.deb           Debian, Ubuntu, Raspberry Pi OS
#
#   scripts/package-linux.sh VERSION
#
# ARCH is the kind of this machine, x86_64 or aarch64. It needs Zig 0.17 (ZIG,
# or zig on the path), Ubuntu 24.04 or a Debian of that time, dpkg-dev, and
# glslc. Nothing of it needs root.
#
# The program runs with glibc 2.36 and later: Debian 12 and Raspberry Pi OS 12
# have that one. It speaks to Wayland and X11 by itself, so it needs only libc
# and Vulkan of the system. libpng, libwebp, and zlib are in it.
set -euo pipefail
version=${1:?usage: scripts/package-linux.sh VERSION}
zig=${ZIG:-zig}
case $("$zig" version) in
  0.17.*) ;;
  *) echo "Lookout needs Zig 0.17, and $zig is $("$zig" version). Put 0.17 first on the PATH, or name it with ZIG." >&2; exit 1 ;;
esac
top=$(cd "$(dirname "$0")/.." && pwd)
cd "$top"
arch=$(uname -m)
case $arch in
  x86_64) deb_arch=amd64 cpu=baseline ;;
  # The chip of a Pi 4 has no instructions for AES and SHA-2. Zig counts them to
  # the A72, and a secure connection would end the app there.
  aarch64) deb_arch=arm64 cpu=cortex_a72-aes-sha2 ;;
  *) echo "no package for $arch" >&2; exit 1 ;;
esac
out=$top/zig-out/linux-package
libs=$out/libs
tree=$out/tree
stage=$out/deb
rm -rf "$tree" "$stage"
mkdir -p "$libs" "$tree" "$stage/DEBIAN"

# The headers and the static libraries, from the packages of this system. In a
# folder of their own, as /usr/include has the headers of a newer glibc.
if [ ! -f "$libs/ready" ]; then
  (mkdir -p "$libs/deb" && cd "$libs/deb" && apt-get download libpng-dev libwebp-dev libsharpyuv0 zlib1g-dev libvulkan-dev libvulkan1)
  for deb in "$libs"/deb/*.deb; do dpkg-deb -x "$deb" "$libs"; done
  # Zig looks in lib and include only, and Debian has a folder for each kind of
  # machine.
  for f in "$libs/usr/lib/$arch-linux-gnu"/*.a "$libs/usr/lib/$arch-linux-gnu"/libvulkan.so*; do ln -sf "$arch-linux-gnu/$(basename "$f")" "$libs/usr/lib/"; done
  for f in "$libs/usr/include/$arch-linux-gnu"/*; do [ ! -e "$f" ] || ln -sf "$arch-linux-gnu/$(basename "$f")" "$libs/usr/include/"; done
  touch "$libs/ready"
fi

target=(-Dtarget="$arch-linux-gnu.2.36" -Dcpu="$cpu" -Doptimize=fast --search-prefix "$libs/usr" --prefix "$out/build")
. scripts/chart-store.sh
"$zig" build lib "${target[@]}" $store
(cd ztk && "$zig" build "${target[@]}" "-Dcore=$out/build/lib" "-Dversion=$version")

# The program finds its folders beside its own file, also through a link.
app=$tree/usr/lib/lookout-marine
mkdir -p "$app" "$tree/usr/bin" "$tree/usr/share/applications" "$tree/usr/share/doc/lookout-marine"
install -m 755 "$out/build/bin/lookout" "$app/lookout"
# The debug data is three quarters of the program.
strip -g "$app/lookout"
cp -R "$out/build/bin/app" "$app/app"
ln -s ../lib/lookout-marine/lookout "$tree/usr/bin/lookout-marine"
cp ztk/linux/org.beetlebug.LookoutMarine.desktop "$tree/usr/share/applications/"
mkdir -p "$tree/usr/share/icons"
cp -R assets/icons/hicolor "$tree/usr/share/icons/hicolor"
{ cat LICENSE; printf '\n\n'; cat THIRD-PARTY-NOTICES.md; } > "$tree/usr/share/doc/lookout-marine/copyright"
chmod -R u=rwX,go=rX "$tree"
find "$app/app" -type f -exec chmod 644 {} +

tar=$top/LookoutMarine-$version-linux-$arch.tar.gz
tar -czf "$tar" --owner=0 --group=0 -C "$tree" usr
echo "$tar"

cp -a "$tree/usr" "$stage/usr"
# dpkg-shlibdeps wants a folder debian with a file control.
mkdir -p "$out/debian"
printf 'Source: lookout-marine\n\nPackage: lookout-marine\nArchitecture: any\n' > "$out/debian/control"
depends=$(cd "$out" && dpkg-shlibdeps -O "$stage/usr/lib/lookout-marine/lookout" | sed -n 's/^shlibs:Depends=//p')
# A version with a dash, such as 1.0.0-alpha1, comes before 1.0.0 for dpkg only
# with a tilde.
cat > "$stage/DEBIAN/control" <<END
Package: lookout-marine
Version: ${version/-/\~}
Architecture: $deb_arch
Maintainer: Jeremy Collins <jeremy.collins@beetlebug.org>
Installed-Size: $(du -sk "$stage/usr" | cut -f 1)
Section: misc
Priority: optional
Depends: $depends
Recommends: mesa-vulkan-drivers, libasound2t64 | libasound2
Description: S-57 and S-101 chart plotter
 Lookout Marine shows nautical charts, own ship, and the ships around you. It
 has plugins for own ship, AIS, NMEA 0183, Signal K, and laylines.
END
deb=$top/lookout-marine_${version}_$deb_arch.deb
# Ubuntu takes zstd by itself, and the checks of Debian refuse that.
dpkg-deb -Zxz --build --root-owner-group "$stage" "$deb" > /dev/null
echo "$deb"
