#!/bin/sh
# The sheet of the symbols loads once at a start, also on a screen with a density that is
# no short number, and on a device that holds only a smaller sheet, as an iPhone does:
#     test/core/sheet.sh zig-out/bin/lookout CHART
set -eu
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
for way in "1 16384" "1.3333333 16384" "2 2048"; do
  set -- "$1" "$2" $way
  for start in first next; do
    mkdir -p "$t/$3"
    HOME=$t/$3 XDG_CONFIG_HOME=$t/$3/config XDG_DATA_HOME=$t/$3/data XDG_CACHE_HOME=$t/$3/cache \
      ZTK_HEADLESS=1 ZTK_SCALE=$3 LOOKOUT_MAXDIM=$4 "$1" "$here/sheet.tcl" "$2" > "$t/log" 2>&1 || { cat "$t/log"; exit 1; }
    grep -a '^sprite sheet' "$t/log"
    # A sheet that is too large is made again, and says so. That is no load.
    n=$(grep -ac '^sprite sheet.*(baked)\|^sprite sheet.*(cache)' "$t/log")
    [ "$n" = 1 ] || { echo "FAILED the sheet loaded $n times at the density $3, $start start"; exit 1; }
  done
done
echo "ok the sheet of the symbols loads once"
