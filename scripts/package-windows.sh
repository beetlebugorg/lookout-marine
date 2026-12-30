#!/bin/sh
# Builds the Windows zip of the ztk app: LookoutMarine-VERSION-windows-x64.zip
# in the folder of the checkout, with LookoutMarine.exe, its scripts in app/,
# and its plugins.
#
#   sh scripts/package-windows.sh VERSION
#
# It needs Zig 0.17 (ZIG, or zig on the path) and runs in Git Bash on
# Windows x64.
# The steps of the core are those of ztk/chart/README.md: windows-gnu,
# since ztk builds for no other ABI, and the compiler_rt of Zig 0.16 out
# of libtile57.a, since the one of Zig 0.17 has the same symbols.
set -eu
version=${1:?usage: sh scripts/package-windows.sh VERSION}
zig=${ZIG:-zig}
case $("$zig" version) in
  0.17.*) ;;
  *) echo "Lookout needs Zig 0.17, and $zig is $("$zig" version). Put 0.17 first on the PATH, or name it with ZIG." >&2; exit 1 ;;
esac
top=$(cd "$(dirname "$0")/.." && pwd)
cd "$top"

. scripts/chart-store.sh
"$zig" build lib -Dtarget=x86_64-windows-gnu -Doptimize=fast $store
"$zig" build plugins -Doptimize=fast
"$zig" ar d zig-out/lib/libtile57.a compiler_rt.obj

cd ztk
rm -rf zig-out/package
"$zig" build package -Dtarget=x86_64-windows-gnu -Doptimize=fast "-Dversion=$version"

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
