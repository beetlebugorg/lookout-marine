# A demo waits until its charts are there, as after a cold start of a small computer.
# It needs a display, because the time of a window with none is not real:
#
#   xvfb-run -a zig-out/bin/lookout test/core/demowait.tcl CHART
#
# CHART has the waters of Annapolis (US5MD1MC). The home has no chart.
#: test demo.wait-1 {the demo begins when its charts are there, and not before}
#: test demo.wait-2 {with no chart it stops with a line that names the place}

set here [file dirname [file normalize [info script]]]
lassign $argv chart
set argv [list [file join $here ../../demo/anchorage.demo] -again -finger]
source [file join $here ../../demo/play.tcl]
wm geometry . 800x600

set failed 0
proc check {what ok} { puts "[expr {$ok ? "ok" : "FAILED"}] $what"; if {!$ok} { set ::failed 1 } }
proc until {script {seconds 20}} {
    set end [expr {[clock milliseconds] + $seconds * 1000}]
    while {![uplevel #0 [list expr $script]] && [clock milliseconds] < $end} { after 20 {set ::tick 1}; vwait ::tick }
    uplevel #0 [list expr $script]
}
proc words {} { expr {[winfo exists .democover.text] ? [.democover.text cget -text] : ""} }

# The first try ends soon, and the next one has time.
set demo::patience 10000
check "it says that it waits" [until {[words] eq "The demo waits for its charts"} 20]
check "no boat sails, and no finger is on the glass" [expr {$demo::server eq "" && ![dict size $demo::down]}]
check "then it stops" [until {[words] eq "The demo stopped, and begins again"} 10]
set demo::patience 60000
check "and waits again" [until {[words] eq "The demo waits for its charts"} 20]
check "still with no boat" [expr {$demo::server eq "" && !$demo::ready}]
# As the app does it for a file of a person
ready::prepare $chart
check "the chart comes, and the boat sails" [until {$demo::server ne ""} 40]
check "the view is the one of the demo" [expr {[lindex [lookout::chart view] 2] > 15.5 && [tcl::mathfunc::hypot {*}[demo::Away 38.9764 -76.4645]] < 2}]
check "the first finger comes" [until {[dict size $demo::down]} 20]
exit $failed
