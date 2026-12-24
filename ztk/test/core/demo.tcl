# A demo plays with the real core, its boat sails, and a real touch ends both.
# It needs a display, because the time of a window with none is not real:
#
#   xvfb-run -a zig-out/bin/lookout test/core/demo.tcl CHART
#
# CHART has the waters of Annapolis (US5MD1MC).

set here [file dirname [file normalize [info script]]]
set argv [list [file join $here ../../demo/annapolis.demo] -again {*}$argv]
source [file join $here ../../demo/play.tcl]

set failed 0
proc check {what ok} { puts "[expr {$ok ? "ok" : "FAILED"}] $what"; if {!$ok} { set ::failed 1 } }
proc until {script {seconds 20}} {
    set end [expr {[clock milliseconds] + $seconds * 1000}]
    while {![uplevel #0 [list expr $script]] && [clock milliseconds] < $end} { after 20 {set ::tick 1}; vwait ::tick }
    uplevel #0 [list expr $script]
}
proc good {line} {
    if {![regexp {^\$(.*)\*(..)$} $line - body sum]} { return 0 }
    set n 0
    foreach c [split $body ""] { set n [expr {$n ^ [scan $c %c]}] }
    expr {$n == "0x$sum"}
}

foreach {text says} {
    "fly 1 2" {*no step "fly"*} "move 1 2" {*wrong count*} "wait long" {*"long" is no number*} "tap \"x" {*quotes*}
    "wait \[exit\]" {*no number*}
} {
    set f [file tempfile path]
    puts $f "# a demo\n$text"
    close $f
    check "a wrong step is an error with its line: $text" [expr {[catch { demo::Read $path } e] && [string match "*line 2$says" $e]}]
    file delete $path
}

check "the demo begins" [until {[winfo exists .demomark]}]
check "the boat sails" [until {$demo::server ne ""}]
set c [socket 127.0.0.1 10110]
fconfigure $c -blocking 0 -buffering line
set lines {}
fileevent $c readable { while {[gets $c line] >= 0} { lappend lines [string trim $line] }; if {[eof $c]} { close $c; set ended 1 } }
until {[llength $lines] > 9}
check "each sentence of it has the right sum" [expr {[llength $lines] > 9 && 0 ni [lmap l $lines { good $l }]}]
set was [lookout::chart view]
check "a finger is on the glass" [until {[dict size $demo::down] && [winfo exists .demofinger90]}]
check "the chart moves" [until {[lookout::chart view] ne $was}]
# A tap on the report is the last thing before the demo begins again.
check "the demo opens a report" [until {[pick::shown]} 40]
check "it closes the report" [until {![pick::shown]}]
check "it begins again" [until {$demo::line < 8} 10]
until {[dict size $demo::down]}

ztk::inject . touch down 0 100 150
check "a real touch ends the demo" [expr {!$demo::playing && ![winfo exists .demomark] && ![winfo exists .demofinger90]}]
check "no finger of the demo is left on the chart" [expr {[dict keys $chart::fingers] eq "0"}]
check "the boat is gone" [until {[info exists ended]} 3]
check "and nobody can connect to it" [catch { socket 127.0.0.1 10110 }]
set was [lookout::chart view]
foreach x {120 140 160} { ztk::inject . touch move 0 $x 170; until 0 .05 }
until 0 .2
ztk::inject . touch up 0 160 170
check "the same touch moves the chart" [until {[lookout::chart view] ne $was} 3]
exit $failed
