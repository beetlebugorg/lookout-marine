#!/bin/sh
# Runs the tests with the real core, one after the other, and ends with 1 when one fails:
#     test/core/all.sh zig-out/bin/lookout US5MD1MC.000 ?NAME ...?
# With names, such as `online pick`, it runs only those. Each test gets a home of its
# own. What a test prints comes only when it fails, or all of it with LOG=FOLDER.
#
# Not in it: `noaa-speed`, which goes to the server of NOAA, and the ones with `screen`
# in their name, which make pictures for a person.
here=$(cd "$(dirname "$0")" && pwd)
program=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
cell=$(cd "$(dirname "$2")" && pwd)/$(basename "$2")
shift 2
only=" $* "
all=$(mktemp -d)
trap 'rm -rf "$all"' EXIT
trap 'exit 1' INT TERM
log=${LOG:-$all/log}
mkdir -p "$log"
# A port where no boat sends
export LOOKOUT_NMEA=127.0.0.1:1 ZTK_HEADLESS=1
bad=
ran=0

run() {
    name=$1
    shift
    case $only in "  " | *" $name "*) ;; *) return 0 ;; esac
    ran=$((ran + 1))
    home=$all/home
    mkdir "$home"
    from=$(date +%s)
    HOME=$home XDG_CONFIG_HOME=$home/config XDG_DATA_HOME=$home/data XDG_CACHE_HOME=$home/cache timeout 400 "$@" > "$log/$name.log" 2>&1
    code=$?
    rm -rf "$home"
    if [ $code = 0 ] && ! grep -aqE '^(FAILED|FAIL|not ok)|bgerror|invalid command' "$log/$name.log"; then
        echo "ok      $name, $(($(date +%s) - from)) s"
    else
        echo "FAILED  $name, code $code, $(($(date +%s) - from)) s"
        tail -n 40 "$log/$name.log" | sed 's/^/        /'
        bad="$bad $name"
    fi
}
tcl() { script=$1; shift; run "$script" "$program" "$here/$script.tcl" "$@"; }
sh_() { script=$1; shift; run "$script" sh "$here/$script.sh" "$program" "$@"; }
boat() { script=$1; shift; run "$script" env "$@" sh "$here/boat.sh" "$program" "$here/$script.tcl" ${chart:-}; }
screen() { script=$1; shift; run "$script" env -u ZTK_HEADLESS xvfb-run -a -s "-screen 0 1400x1000x24 -noreset" sh "$here/$script.sh" "$program" "$@"; }

made=$all/$(basename "$cell" .000).pmtiles
mkdir "$all/make"
HOME=$all/make XDG_CONFIG_HOME=$all/make/config XDG_DATA_HOME=$all/make/data "$program" "$here/prepare.tcl" "$cell" "$made" > "$log/prepare.log" 2>&1 ||
    { cat "$log/prepare.log"; exit 1; }

for name in gestures moving nocharts; do tcl $name; done
tcl sharp 1
for name in alone dusk jump night nocover pick tap way screen; do tcl $name "$made"; done
tcl waits "$cell"
for name in broken close last mariner marks pictures kinds; do sh_ $name "$made"; done
for name in depths full level library names noaa online scamin sets; do sh_ $name; done
sh_ setup "$cell"
boat boat
boat follow MOVE=1 QUIET=16
boat symbols QUIET=30
chart=$made
boat rest QUIET=40 MOVE=1
run signalk sh "$here/signalk.sh" "$program" "$here/signalk.tcl"
if command -v xvfb-run > /dev/null; then
    screen single "$made"
    screen ready
    screen charts "$made"
else
    echo "not run: single, ready, and charts, which need xvfb-run"
fi

[ $ran -gt 0 ] || { echo "there is no test$only"; exit 1; }
if [ -n "$bad" ]; then echo "$ran ran, and these failed:$bad"; exit 1; fi
echo "$ran ran, and all are green"
