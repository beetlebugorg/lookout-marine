#!/bin/sh
# Does each golden cry? A page that opens, or closes, in one picture must be red at each
# size, and a run that is just as the golden says must be green.
#     test/smooth/golden.sh zig-out/bin/lookout
set -eu
mine=$(cd "$(dirname "$0")" && pwd)
app=$1
export ZTK_HEADLESS=1
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
bad=0
for golden in "$mine"/golden/*.tsv; do
    size=$(basename "$golden" .tsv)
    "$app" "$mine/made-up.tcl" "$golden" "$t"
    if ! "$app" "$mine/sheet.tcl" "$t" "$golden" firm > "$t/said" 2>&1; then echo "$size: red with no fault"; cat "$t/said"; bad=1; fi
    for side in y h; do
        rm -f "$t/firm.tsv"
        "$app" "$mine/made-up.tcl" "$golden" "$t" .page $side
        ! "$app" "$mine/sheet.tcl" "$t" "$golden" firm > "$t/said" 2>&1 || { echo "$size: a page that jumps is green"; bad=1; }
        # Each interaction with a page that moves, but for one whose golden has that very fault.
        for name in $(awk -F '\t' -v s=$side '$2 == "way" && $3 == ".page" && $4 == s && $6 > 40 { m[$1] = 1 } $2 == "known" && $4 == ".page" && $5 == s { k[$1] = 1 } $2 == "sometimes" && $3 == ".page" { print $1 } END { for (n in m) if (!k[n]) print n }' "$golden" | sort -u); do
            grep -q "^$name: new and not even: Jump, .page $side" "$t/said" || { echo "$size: $name: the page jumps, and nothing cries ($side)"; bad=1; }
        done
    done
done
[ $bad = 1 ] || echo "each golden cries when a page jumps"
exit $bad
