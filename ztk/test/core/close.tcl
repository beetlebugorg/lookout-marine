# A choice just before the app closes, with the real core:
#     test/core/close.sh zig-out/bin/lookout CHART
# The first start sets the safety depth while the core still opens the chart, and
# closes at once. The second one must know it.
#: test settings.live-3 {A safety depth that a person sets just before the app closes is there at the next start}
lassign $argv start chart
set argv [list $chart]
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
start::close
if {$start eq "first"} {
    lookout::mariner set safety-contour 7 safety-depth 8
    exit 0
}
set now [list [lookout::mariner get safety-contour] [lookout::mariner get safety-depth]]
if {$now ne "7.0 8.0"} { puts "FAIL the next start has $now"; exit 1 }
puts "ok the next start has the safety depth"
exit 0
