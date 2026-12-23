#!/bin/sh
# Builds the Windows zip of the ztk app: LookoutMarine-VERSION-windows-x64.zip
# in the folder of the checkout, with LookoutMarine.exe and its plugins.
#
#   ZIG16=... ZIG17=... sh scripts/package-windows.sh VERSION
#
# The core builds with Zig 0.16 (ZIG16) and the ztk app with Zig 0.17
# (ZIG17); both default to zig. It runs in Git Bash on Windows x64.
# The steps are those of ztk/chart/README.md: the core for windows-gnu,
# since ztk builds for no other ABI, and the compiler_rt of Zig 0.16 out
# of libtile57.a, since the one of Zig 0.17 has the same symbols.
set -eu
version=${1:?usage: sh scripts/package-windows.sh VERSION}
z16=${ZIG16:-zig}
z17=${ZIG17:-zig}
top=$(cd "$(dirname "$0")/.." && pwd)
cd "$top"

bash scripts/build-wamr.sh windows-x64-gnu
"$z16" build lib -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseFast -Dplugins=true
"$z16" build plugins -Doptimize=ReleaseFast
"$z17" ar d zig-out/lib/libtile57.a compiler_rt.obj

cd ztk/chart
rm -rf zig-out/package
"$z17" build package -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseFast -Dplugins=true \
  "-Dversion=$version" -Dplugin-dir=../../zig-out/plugins-bundled

zip=$top/LookoutMarine-$version-windows-x64.zip
rm -f "$zip"
cd zig-out/package/LookoutMarine
# 7-Zip is on the Windows runners of GitHub, and the tar of Windows 10 and
# later writes a zip too. Compress-Archive of Windows PowerShell 5 writes
# the folders with backslashes, and unzip on other systems reads them as part
# of the name.
if command -v 7z > /dev/null; then
  7z a -tzip -bd -bso0 "$zip" .
else
  "$(cygpath -u "$SYSTEMROOT")/System32/tar.exe" -a -c -f "$(cygpath -w "$zip")" *
fi
echo "$zip"
