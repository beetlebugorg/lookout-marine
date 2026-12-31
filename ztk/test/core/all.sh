#!/bin/sh
# Runs the tests with the real core, one after the other, and ends with 1 when one fails:
#     test/core/all.sh zig-out/bin/lookout US5MD1MC.000 ?NAME ...?
# With names, such as `online pick`, it runs only those. Each test gets a home of its
# own. What a test prints comes only when it fails, or all of it with LOG=FOLDER.
#
# With LIVE=1 each test draws from the chart file: its home begins with the switch
# `lookout::library from-files` on, and it gets the cell and no prepared chart. What fails
# then and not without it is work for the live charts, or a test of the prepared ones only.
#
# No test has a way to the internet (../offline.py): one that tries to go out fails, and
# its log names the address.
#
# Not in it: `noaa-speed`, which needs a folder with files of NOAA, the ones with `screen` in
# their name and `demo`, which make pictures for a person, and `chart`, `reference`, and
# `person`, which have a step or a command of their own. Nor `store`, which needs its own
# build. Nor `demo-numbers`, which plays a demo in real time. It needs python3 and the
# `timeout` of GNU, so on a Mac: brew install coreutils.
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

offline() { python3 "$here/../offline.py" "$@"; }
run() {
    name=$1
    shift
    case $only in "  " | *" $name "*) ;; *) return 0 ;; esac
    ran=$((ran + 1))
    home=$all/home
    mkdir "$home"
    if [ -n "${LIVE:-}" ]; then
        mkdir -p "$home/config/lookout-marine"
        echo '{"chartsets": {"from-files": true}}' > "$home/config/lookout-marine/settings.json"
    fi
    from=$(date +%s)
    HOME=$home XDG_CONFIG_HOME=$home/config XDG_DATA_HOME=$home/data XDG_CACHE_HOME=$home/cache offline timeout 400 "$@" > "$log/$name.log" 2>&1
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
HOME=$all/make XDG_CONFIG_HOME=$all/make/config XDG_DATA_HOME=$all/make/data offline "$program" "$here/prepare.tcl" "$cell" "$made" > "$log/prepare.log" 2>&1 ||
    { cat "$log/prepare.log"; exit 1; }

# Two tests are about a prepared file, so they get one in both ways. A live chart is ready
# at once, so with LIVE there is nothing for `waits` to see.
prepared=$made
[ -z "${LIVE:-}" ] || made=$cell

run offline sh "$here/../offline.sh"
for name in source gestures moving nocharts; do tcl $name; done
tcl corner "$made"
tcl sharp 1
for name in alone away dusk foot jump night pick stands tap way screen; do tcl $name "$made"; done
tcl nocover "$prepared"
[ -n "${LIVE:-}" ] || tcl waits "$cell"
mkdir "$all/one"
cp "$cell" "$all/one/"
tcl same "$all/one" "$all/same"
for name in broken close last mariner marks pictures; do sh_ $name "$made"; done
sh_ undrawn "$made"
sh_ sheet "$made"
sh_ kinds "$prepared"
for name in depths fromfiles full level library names noaa scamin sets; do sh_ $name; done
sh_ online "$made"
sh_ setup "$cell"
sh_ ahead "$made"
sh_ danger "$made"
sh_ plugins "$(dirname "$program")/plugins/org.beetlebug.ownship.wasm"
for name in signalk nmea0183; do run "odd-$name" sh "$here/odd.sh" "$program" $name; done
tcl water "$made" -76.47 38.97
boat boat
boat follow MOVE=1 QUIET=16
boat symbols QUIET=30
boat ships QUIET=60
chart=$made
boat rest QUIET=40 MOVE=1
cp "$made" "$all/other.${made##*.}"
chart="$made $all/other.${made##*.}"
boat more QUIET=60
run signalk sh "$here/signalk.sh" "$program" "$here/signalk.tcl"
if command -v xvfb-run > /dev/null; then
    screen single "$made"
    screen ready
    screen charts "$made"
    run press env -u ZTK_HEADLESS python3 "$here/sharp.py" "$program" "$here/press.tcl" "$made"
    run demowait env -u ZTK_HEADLESS xvfb-run -a -s "-screen 0 1400x1000x24 -noreset" "$program" "$here/demowait.tcl" "$made"
    # The empty ZTK_HEADLESS is for boat.sh: this one needs the clock of a real window
    run memory env ZTK_HEADLESS= QUIET=300 MOVE=1 xvfb-run -a -s "-screen 0 1400x1000x24 -noreset" sh "$here/boat.sh" "$program" "$here/memory.tcl" "$made"
else
    echo "not run: single, ready, charts, press, demowait, and memory, which need Xvfb"
fi

[ $ran -gt 0 ] || { echo "there is no test$only"; exit 1; }
if [ -n "$bad" ]; then echo "$ran ran, and these failed:$bad"; exit 1; fi
echo "$ran ran, and all are green"
