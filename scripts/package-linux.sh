#!/bin/bash
# Builds the packages of the new app (ztk/) for Linux, in the folder of the
# checkout:
#
#   LookoutMarine-VERSION-linux-ARCH.tar.gz   a folder usr, for each system
#   lookout-marine_VERSION_ARCH.deb           Debian, Ubuntu, Raspberry Pi OS
#
#   scripts/package-linux.sh VERSION ?ARCH?
#
# ARCH is x86_64 or aarch64, and by itself the kind of this machine. An x86_64
# machine can make the aarch64 files too, after its own, with llvm-strip and
# llvm-readelf. It needs Zig 0.17 (ZIG, or zig on the path), Ubuntu 24.04 or a
# Debian of that time, dpkg-dev, and glslc. Nothing of it needs root.
#
# The program runs with glibc 2.36 and later: Debian 12 and Raspberry Pi OS 12
# have that one. It speaks to Wayland and X11 by itself, so it needs only libc
# and Vulkan of the system. libpng, libwebp, and zlib are in it.
set -euo pipefail
version=${1:?usage: scripts/package-linux.sh VERSION ?ARCH?}
zig=${ZIG:-zig}
case $("$zig" version) in
  0.17.*) ;;
  *) echo "Lookout needs Zig 0.17, and $zig is $("$zig" version). Put 0.17 first on the PATH, or name it with ZIG." >&2; exit 1 ;;
esac
top=$(cd "$(dirname "$0")/.." && pwd)
cd "$top"
arch=${2:-$(uname -m)}
case $arch in
  x86_64) deb_arch=amd64 cpu=baseline ;;
  # The chip of a Pi 4 has no instructions for AES and SHA-2. Zig counts them to
  # the A72, and a secure connection would end the app there.
  aarch64) deb_arch=arm64 cpu=cortex_a72-aes-sha2 ;;
  *) echo "no package for $arch" >&2; exit 1 ;;
esac
here=$(uname -m)
own=$top/zig-out/linux-package
out=$own
# The files for the other kind have a folder of their own.
[ "$arch" = "$here" ] || out=$own-$arch
libs=$out/libs
tree=$out/tree
stage=$out/deb
rm -rf "$tree" "$stage"
mkdir -p "$libs" "$tree" "$stage/DEBIAN"

# The headers and the static libraries, from the packages of this system. In a
# folder of their own, as /usr/include has the headers of a newer glibc.
if [ "$arch" != "$here" ]; then
  [ "$here $arch" = "x86_64 aarch64" ] || { echo "no package for $arch on $here" >&2; exit 1; }
  # What the package depends on is asked of the one of this machine, see below.
  [ -s "$own/depends" ] || { echo "First make the package of this machine: scripts/package-linux.sh $version" >&2; exit 1; }
  sh scripts/linux-arm64-libs.sh "$libs"
elif [ ! -f "$libs/ready" ]; then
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
if [ "$arch" = "$here" ]; then strip -g "$app/lookout"; else llvm-strip -g "$app/lookout"; fi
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
needed() { "$1" -d "$stage/usr/lib/lookout-marine/lookout" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' | grep -v '^ld-linux' | sort; }
if [ "$arch" = "$here" ]; then
  # dpkg-shlibdeps wants a folder debian with a file control.
  mkdir -p "$out/debian"
  printf 'Source: lookout-marine\n\nPackage: lookout-marine\nArchitecture: any\n' > "$out/debian/control"
  depends=$(cd "$out" && dpkg-shlibdeps -O "$stage/usr/lib/lookout-marine/lookout" | sed -n 's/^shlibs:Depends=//p')
  echo "$depends" > "$out/depends"
  needed readelf > "$out/needed"
else
  # dpkg-shlibdeps reads no program of another kind. The packages have the same
  # names there, when both programs need the same libraries.
  needed llvm-readelf | cmp - "$own/needed" || { echo "The program for $arch needs other libraries than the one for $here." >&2; exit 1; }
  depends=$(cat "$own/depends")
fi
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
