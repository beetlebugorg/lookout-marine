#!/bin/sh
# A second start of the app gives its files to the window that is open:
#     test/core/single.sh zig-out/bin/lookout CHART.pmtiles
# The first program is a script, so it can say what it got. The second one is
# the app as a person starts it.
set -e
here=$(cd "$(dirname "$0")" && pwd)
app=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
home=$(mktemp -d)
trap 'kill $first $xvfb 2>/dev/null; rm -rf "$home"' EXIT
export HOME="$home" XDG_CONFIG_HOME="$home/config" XDG_DATA_HOME="$home/data"
# With ZTK_HEADLESS=1 the timers of ztk run at once, also the one that hangs up
# on a silent program after 5 s. So this one needs a display.
if [ "$(uname)" = Linux ] && [ -z "$DISPLAY$WAYLAND_DISPLAY" ]; then
    Xvfb -displayfd 3 -screen 0 1400x1000x24 3> "$home/display" 2>/dev/null & xvfb=$!
    for i in $(seq 50); do [ -s "$home/display" ] && break; sleep 0.1; done
    [ -s "$home/display" ] || { echo "single: SKIP, no display and no Xvfb"; exit 77; }
    export DISPLAY=":$(cat "$home/display")"
fi
case $(uname) in
    Darwin) config="$home/Library/Application Support/LookoutMarine" ;;
    *) config="$home/config/lookout-marine" ;;
esac
door="$config/window"
chart="$home/a [chart] {ä.pmtiles"
cp "$2" "$chart"
fail() { echo "single: $1" >&2; exit 1; }
private() { [ "$(stat -c %a "$door" 2>/dev/null || stat -f %Lp "$door")" = 600 ] || fail "the mode of the door is not 600"; }
up() { for i in $(seq 100); do [ -s "$door" ] && return; sleep 0.1; done; fail "no door after 10 s"; }

"$app" "$here/single.tcl" "$config" "$chart" > "$home/out" 2>&1 & first=$!
up
private
cd "$home"
timeout 20 "$app" "a [chart] {ä.pmtiles" gone.pmtiles || fail "the second start did not end"
wait $first || { cat "$home/out" >&2; fail "the first program"; }

# Another program can have the port of an app that crashed. It gets no path, and
# the app opens.
rm "$door"
"$app" "$here/single.tcl" "$config" false > "$home/out" 2>&1 & first=$!
up
timeout 15 "$app" "$chart" > "$home/more" 2>&1 || true
grep -q "charts opened" "$home/more" || fail "a false app keeps the app closed"
wait $first || { cat "$home/out" >&2; fail "a false app"; }

# The door of a program that ended keeps nobody out. This one is the app itself.
old=$(cat "$door")
"$app" > "$home/out" 2>&1 & first=$!
for i in $(seq 100); do [ "$(cat "$door")" != "$old" ] && break; sleep 0.1; done
[ "$(cat "$door")" != "$old" ] || fail "an old door keeps the app closed"
# The app opens its door in a callback, and a script at its top. A number such as
# 0600 was not the same in both.
private
timeout 20 "$app" > "$home/more" 2>&1 || fail "the second start did not end"
grep -q "charts opened" "$home/more" && fail "the second start opened a window"
kill -0 $first || fail "the first window closed"
# The sign of a window is that the core opened: a start that ends early opens no
# core.
LOOKOUT_MULTI=1 timeout 5 "$app" > "$home/more" 2>&1 || true
grep -q "charts opened" "$home/more" || fail "LOOKOUT_MULTI opened no window"
echo "single: passed"
