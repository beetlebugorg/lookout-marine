# The screen at rest, with the real core and a boat that sails:
#
#   QUIET=40 MOVE=1 test/core/boat.sh zig-out/bin/lookout test/core/rest.tcl CHART ?FOLDER?
#
# It rests after some seconds in place of three minutes. FOLDER gets a picture of
# each state.
lassign $argv file out
set argv [list $file]
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
set bad 0
proc check {what condition} {
    if {[uplevel #0 [list expr $condition]]} { puts "ok $what" } else { puts "FAILED $what"; set ::bad 1 }
}
# With no display the timers of the app do not follow the clock, so this takes the
# steps of the rest at their time.
set stepped 0
proc wait {condition {ms 20000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { return 0 }
        if {[clock milliseconds] > $::stepped + 300} { set ::stepped [clock milliseconds]; rest::Step0 }
        set ::tick 0
        after 5 {set ::tick 1}
        vwait ::tick
    }
    return 1
}
proc shoot {name} {
    if {$::out eq ""} return
    wait 0 700
    set f [open $::out/$name.png wb]
    puts -nonewline $f [binary decode base64 [ztk::snapshot .]]
    close $f
}
proc box {w} { list [winfo rootx $w] [winfo rooty $w] [expr {[winfo rootx $w] + [winfo width $w]}] [expr {[winfo rooty $w] + [winfo height $w]}] }

rename rest::Step rest::Step0
proc rest::Step {} {}

wm geometry . [expr {[info exists env(SIZE)] ? $env(SIZE) : "1024x600"}]
splash::done
catch {start::over}
proc rest::Full {} { return 1 }
check "the chart is open" {[wait {[lookout::chart state] eq "open" && ![lookout::chart building]}]}
check "the boat is there" {[wait {[dict get [lookout::boat position] state] eq "live"}]}
::lookout::chart follow 1
wait 0 1500

check "a ship comes near" {[wait {[winfo exists .alert]}]}
shoot alarm
rest::watch 1500
wait 0 2500
check "nothing rests while the alarm waits" {[rest::state] eq "chart"}
foreach a [::lookout::alert list] { ::lookout::alert ack [dict get $a id] }
wait {![winfo exists .alert]} 5000
shoot use
check "it rests with a boat that sails" {[wait {[rest::state] eq "rest"} 8000]}
shoot rest-1
set seen {}
set near 0
set woke 0
for {set i 0} {$i < 40} {incr i} {
    wait 0 200
    if {[rest::state] ne "rest"} { incr woke; continue }
    lassign [box .bar] x y r b
    lappend seen $x
    lassign $::rest::where bx by
    if {$bx > $x && $bx < $r && $by > [winfo rooty .scale] && $by < $b} { incr near }
}
check "the card goes its way" {[llength [lsort -unique $seen]] > 10}
check "it is never on the boat" {!$near}
check "it rests all the time" {!$woke}
shoot rest-2
# The look of the app at its own charts would take these words away again.
proc ready::Old {} {}
hud::status old "Old charts may be missing a danger"
check "what the app says stands on the card" {[wait {[winfo ismapped .bar.words] && [.bar.words cget -text] eq "Old charts may be missing a danger"} 15000] && [rest::state] eq "rest"}
shoot rest-says
screen::scheme night
shoot night
screen::scheme day
hud::status old ""
wait 0 300
ztk::inject . touch down 1 300 200
ztk::inject . touch up 1 300 200
wait 0 600
check "a tap brings all back, and opens nothing" {[rest::state] eq "chart" && [winfo width .bar] > 900 && ![pick::shown] && [lookout::chart follow] ne "off"}
check "it rests again" {[wait {[rest::state] eq "rest"} 6000]}
set lost 0
rename rest::Call rest::Call0
proc rest::Call {} { incr ::lost; set ::rest::after 2000; Call0 }
check "a lost position brings all back" {[wait {$::lost} 60000] && [rest::state] eq "chart"}
shoot lost
check "it rests again, with the word" {[wait {[rest::state] eq "rest"} 8000] && [winfo ismapped .bar.fix]}
shoot rest-lost
exit $bad
