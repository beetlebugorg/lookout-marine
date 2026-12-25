#!/bin/sh
# Tries a .deb for arm64 in a fresh Debian 13, with no screen: apt installs
# it, and a person who is not root starts the app with no network.
#
#   scripts/try-package.sh FILE.deb COMMIT
#
# It ends with 0 only when the app names COMMIT as its build, shows the
# coastline, and all five plugins run. It needs docker, on arm64 or with qemu.
set -eu
deb=${1:?usage: scripts/try-package.sh FILE.deb COMMIT}
commit=${2:?usage: scripts/try-package.sh FILE.deb COMMIT}
box=lookout-try-$$
log=$(mktemp)
trap 'rm -f "$log"; docker rm -f "$box" > /dev/null 2>&1' EXIT

docker run -d --quiet --pull always --platform linux/arm64 --name "$box" debian:13 sleep 3600 > /dev/null
docker cp -q "$deb" "$box:/tmp/lookout.deb"
docker exec -e DEBIAN_FRONTEND=noninteractive "$box" sh -ec '
  chmod 644 /tmp/lookout.deb
  apt-get -q update
  apt-get -qy install /tmp/lookout.deb
  dpkg-query -W lookout-marine' > "$log" 2>&1 || { cat "$log"; exit 1; }
tail -n 1 "$log"

docker network disconnect bridge "$box"
docker exec -i -u 1000:1000 -e HOME=/tmp/home -e ZTK_HEADLESS=1 "$box" \
  sh -ec 'cat > /tmp/try.tcl; mkdir "$HOME"; timeout 300 lookout-marine /tmp/try.tcl "$1"' - "$commit" << 'END'
set commit [lindex $argv 0]
puts "Build of [lookout::build]"
if {[lindex [lookout::build] end] ne $commit} { puts "FAILED: it is not the build of $commit"; exit 1 }

# Waits until SCRIPT gives true, 120 s at most.
proc until {name script} {
    set end [expr {[clock seconds] + 120}]
    while {![uplevel #0 [list expr $script]]} {
        if {[clock seconds] > $end} { puts "FAILED: $name"; exit 1 }
        after 20 {incr ::tick}
        vwait ::tick
    }
    puts "ok $name"
}
set argv {}
source /usr/lib/lookout-marine/app/main.tcl
until "the chart is open" {[lookout::chart state] eq "open" && [lookout::chart scale] > 0}

# With no screen the clock of ztk jumps from timer to timer, so those of the app
# would keep it busy. The next question goes out after the answer to the last.
foreach id [after info] { after cancel $id }
proc heard {status value} {
    set ::live [lmap p $value { if {![dict get $p live]} continue; dict get $p id }]
    if {[llength $::live] != 5} { after 1000 {lookout::plugin list -command heard} }
}
set live {}
lookout::plugin list -command heard
until "five plugins run" {[llength $live] == 5}
exit 0
END
