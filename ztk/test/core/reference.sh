#!/bin/sh
# The examples of the pages about the commands, in a home folder of its own:
#     test/core/reference.sh zig-out/bin/lookout US5MD1MC.000
set -e
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
export HOME=$t/home XDG_CONFIG_HOME=$t/home/config XDG_DATA_HOME=$t/home/data ZTK_HEADLESS="${ZTK_HEADLESS-1}"
mkdir "$HOME"
pages="$here/../../../docs/docs/developer-guide/commands"
# The small app of the first page, as a person starts it: it ends when it shows the
# harbor. A scale such as 1:14,000,000 is still the overview.
awk '/^```tcl/ {on = 1; next} /^```/ {if (on) exit} on' "$pages/index.md" > "$t/small.tcl"
cat >> "$t/small.tcl" <<'END'
proc harbor {} { expr {[scan [string map {, {}} [.bar.text cget -text]] 1:%d n] == 1 && $n < 100000} }
set end [expr {[clock seconds] + 60}]
while {![harbor] && [clock seconds] < $end} { after 5 {set tick 1}; vwait tick }
puts "the small app says [.bar.text cget -text]"
exit [expr {![harbor]}]
END
case $2 in *.000) "$1" "$t/small.tcl" "$2" ;; esac
# A home that has no chart yet
rm -rf "$HOME" && mkdir "$HOME"
"$1" "$here/reference.tcl" "$pages" "$2"
