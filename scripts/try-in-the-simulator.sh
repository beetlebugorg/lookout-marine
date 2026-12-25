#!/bin/sh
# Starts the app of scripts/package-iphone.sh two times in the simulator of
# Xcode, and keeps a picture and the log of each start:
#
#   sh scripts/try-in-the-simulator.sh iPhone|iPad FOLDER
#
# The first start has no chart. The second gets test/cells/US5OR2XF.000,
# from the folder of the app on the simulator. The device is the newest
# iPhone or iPad that Xcode has. The script fails when the app ends before
# its picture: .github/workflows/iphone.yml runs it for an iPhone and an
# iPad. WAIT is the number of seconds before each picture (default 40).
set -eu
kind=${1:?usage: sh scripts/try-in-the-simulator.sh iPhone|iPad FOLDER}
out=${2:?usage: sh scripts/try-in-the-simulator.sh iPhone|iPad FOLDER}
wait=${WAIT:-40}
id=org.beetlebug.lookout-marine.preview
cd "$(dirname "$0")/.."
app=$PWD/zig-out/iphone/LookoutMarine.app
[ -d "$app" ] || { echo "There is no $app: sh scripts/package-iphone.sh" >&2; exit 1; }
mkdir -p "$out"
# The files of --stdout and --stderr need a full path: with a relative
# one, the launch failed with EROFS (a read-only file system), and
# SpringBoard said that it denied the request.
out=$(cd "$out" && pwd)

# The last device of the kind in the list of Xcode is the one of the newest
# runtime.
udid=$(xcrun simctl list devices available | sed -n "s/^ *$kind.*(\([0-9A-F-]\{36\}\)).*/\1/p" | tail -1)
[ -n "$udid" ] || { echo "Xcode has no $kind for its simulator" >&2; exit 1; }
xcrun simctl list devices available | grep "$udid" | sed 's/^ */device: /'
xcrun simctl bootstatus "$udid" -b > /dev/null
xcrun simctl install "$udid" "$app"

# start NAME ARG...: starts the app, waits, keeps NAME.png and NAME.log in
# the folder, and fails when the app ended in that time.
start() {
  name=$1; shift
  log=$out/$kind-$name.log
  pid=$(xcrun simctl launch --terminate-running-process --stdout="$log" --stderr="$log" "$udid" $id "$@" | sed -n 's/.*: *\([0-9][0-9]*\)$/\1/p')
  [ -n "$pid" ] || { echo "FAIL: $kind, $name: the app did not start" >&2; exit 1; }
  sleep "$wait"
  xcrun simctl io "$udid" screenshot "$out/$kind-$name.png" > /dev/null
  # An app of the simulator is a process of the Mac.
  kill -0 "$pid" 2> /dev/null || { echo "FAIL: $kind, $name: the app ended before its picture" >&2; tail -20 "$log" >&2; exit 1; }
  echo "ok: $kind, $name: the app runs after $wait seconds: $out/$kind-$name.png"
}

start first
data=$(xcrun simctl get_app_container "$udid" $id data)
mkdir -p "$data/Documents"
cp test/cells/US5OR2XF.000 "$data/Documents/"
start chart "$data/Documents/US5OR2XF.000"
xcrun simctl terminate "$udid" $id
xcrun simctl shutdown "$udid"
