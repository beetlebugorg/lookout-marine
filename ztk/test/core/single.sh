#!/bin/sh
# A second start of the app gives its files to the window that is open:
#     test/core/single.sh zig-out/bin/lookout CHART.pmtiles
# The first program is a script, so it can say what it got. The second one is
# the app as a person starts it.
set -e
here=$(cd "$(dirname "$0")" && pwd)
app=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
home=$(mktemp -d)
trap 'kill $first 2>/dev/null; rm -rf "$home"' EXIT
export HOME="$home" XDG_CONFIG_HOME="$home/config" XDG_DATA_HOME="$home/data" ZTK_HEADLESS=1
door="$home/config/lookout-marine/window"
chart="$home/a [chart] {ä.pmtiles"
cp "$2" "$chart"
fail() { echo "single: $1" >&2; exit 1; }
up() { for i in $(seq 100); do [ -s "$door" ] && return; sleep 0.1; done; fail "no door after 10 s"; }

"$app" "$here/single.tcl" "$home/config/lookout-marine" "$chart" > "$home/out" 2>&1 & first=$!
up
[ "$(stat -c %a "$door" 2>/dev/null || stat -f %Lp "$door")" = 600 ] || fail "others can read the door"
cd "$home"
timeout 20 "$app" "a [chart] {ä.pmtiles" gone.pmtiles || fail "the second start did not end"
wait $first || { cat "$home/out" >&2; fail "the first program"; }

# Another program can have the port of an app that crashed. It gets no path, and
# the app opens.
rm "$door"
"$app" "$here/single.tcl" "$home/config/lookout-marine" false > "$home/out" 2>&1 & first=$!
up
timeout 15 "$app" "$chart" > "$home/more" 2>&1 || true
grep -q "charts opened" "$home/more" || fail "a false app keeps the app closed"
wait $first || { cat "$home/out" >&2; fail "a false app"; }

# The door of a program that ended keeps nobody out. This one is the app itself.
old=$(cat "$door")
"$app" > "$home/out" 2>&1 & first=$!
for i in $(seq 100); do [ "$(cat "$door")" != "$old" ] && break; sleep 0.1; done
[ "$(cat "$door")" != "$old" ] || fail "an old door keeps the app closed"
timeout 20 "$app" > "$home/more" 2>&1 || fail "the second start did not end"
grep -q "charts opened" "$home/more" && fail "the second start opened a window"
kill -0 $first || fail "the first window closed"
# With no screen the app ends when nothing is left to wait for. So the sign of
# a window is that the core opened, and a start that ends early opens no core.
LOOKOUT_MULTI=1 timeout 10 "$app" > "$home/more" 2>&1 || true
grep -q "charts opened" "$home/more" || fail "LOOKOUT_MULTI opened no window"
echo "single: passed"
