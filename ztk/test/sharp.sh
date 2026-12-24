#!/bin/sh
# The tests of the screens with two pixels for each point, as on a Mac, a phone, and
# the Raspberry Pi. `ztk test` runs them with one.
#     test/sharp.sh ZTK [chart|lines|noaa|screen|window ...]
cd "$(dirname "$0")/.." || exit 1
ztk=$1; shift
[ $# -gt 0 ] || set -- chart lines noaa screen window
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
bad=0
for f; do
    # Outside of `ztk test` tcltest prints only what fails, so this counts itself.
    cat > "$t/run.tcl" <<EOF
package require tcltest
namespace import tcltest::*
set ran 0
rename test Test
proc test {args} { incr ::ran; uplevel 1 [list Test {*}\$args] }
set f [file normalize test/app/$f.test]
info script \$f
source \$f
image create photo p -data [ztk::snapshot .]
puts "RAN \$ran tests, [expr {[image width p] / [winfo width .]}] pixels for each point"
exit
EOF
    "$ztk" --headless --scale 2 --allow file,channels,clock,event "$t/run.tcl" > "$t/out" 2>&1 < /dev/null
    grep -A6 '^==== .* FAILED$' "$t/out" && bad=1
    grep -q '^RAN [1-9][0-9]* tests, 2 pixels' "$t/out" || bad=1
    echo "$f: $(grep '^RAN' "$t/out" || tail -3 "$t/out")"
done
[ $bad = 0 ] && echo "all pass"
exit $bad
