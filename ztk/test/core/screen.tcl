# The chart screen on the real core, with a prepared chart:
#     ZTK_HEADLESS=1 zig-out/bin/lookout test/core/screen.tcl CHART.pmtiles ?PICTURE.png|""? ?boat?
# With the simulated boat of boat.sh, and the word `boat`, its numbers too:
#     test/core/boat.sh zig-out/bin/lookout test/core/screen.tcl CHART.pmtiles "" boat

lassign $argv file picture boat
set argv [list $file]
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]

# With no display the timers run at once, so this waits by the clock.
proc wait {condition {ms 20000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { return 0 }
        set ::tick 0
        after 5 { set ::tick 1 }
        vwait ::tick
    }
    return 1
}
set failed 0
proc shoot {file} {
    update
    set f [open $file wb]
    puts -nonewline $f [binary decode base64 [ztk::snapshot .]]
    close $f
}
proc check {what condition} {
    if {[wait $condition 60000]} { puts "ok      $what" } else { puts "FAILED  $what"; set ::failed 1 }
}

check "the chart opens, and the message goes" {[lookout::chart state] eq "open" && ![lookout::chart building] && ![winfo exists .note]}
check "the scale has its words" {[string match 1:* [.scale.number cget -text]] && [.scale.band cget -text] ne ""}
set before [lookout::chart scale]
::lookout::chart zoom 1
check "plus makes the scale half" {abs([lookout::chart scale] / $before - 0.5) < 0.02}

lookout::chart rotate 740 400 640 500
check "the needle turns with the chart" {[dict get [ztk::accessible .compass] -name] eq "Turn north up"}
# The pins say where north is.
lookout::chart pin a {*}[lrange [lookout::chart view] 0 1]
lookout::chart pin b [lindex [lookout::chart view] 0] [expr {[lindex [lookout::chart view] 1] + 0.001}]
check "the needle points to north" {
    [dict exists [lookout::chart pins] b] && [regexp {^M([0-9.]+) ([0-9.]+)} [icon-north cget -data] -> x y] &&
    abs(atan2($y - 12, $x - 12) - atan2([lindex [dict get [lookout::chart pins] b] 1] - [lindex [dict get [lookout::chart pins] a] 1],
        [lindex [dict get [lookout::chart pins] b] 0] - [lindex [dict get [lookout::chart pins] a] 0])) < 0.05
}
.compass invoke
check "a press turns it back" {[dict get [ztk::accessible .compass] -name] in {"Turn with the boat" "North is up"}}

lookout::chart go -76.4625 38.9625
pick::ask 512 384
check "the report opens, with a ring" {[pick::shown] && [.report.title cget -text] ne "" && [winfo ismapped .mark]}
.report.copy invoke
check "the copy has the title" {[lindex [split [clipboard get] \n] 0] eq [.report.title cget -text]}
# The app remembers the colors of the run before.
screen::scheme day
screen::toggle
check "night" {[lookout::mariner get scheme] eq "night" && $::screen::night}
# The text of the core, when the two lines in the bar are that text
proc fix {} {
    set shown [.bar.numbers.fix.text cget -text]
    set text [hud::written]
    if {$text ne "" && $shown eq [hud::Table $text]} { return $text }
    string map {\n " " "  " " "} $shown
}
if {$boat ne "boat"} { check "with no boat, a button connects a position" {[fix] eq "Connect a position"} }
if {$boat eq "boat"} {
    check "the position of the boat" {[fix] eq [lookout::format position -76.4767 38.9763]}
    check "the numbers of the boat come" {[string is double [.bar.numbers.speed.value cget -text]] && [string is double [.bar.numbers.depth.value cget -text]] && [string match *° [.bar.numbers.course.value cget -text]]}
    check "the banner of the alarm" {[winfo exists .alert] && [winfo ismapped .alert] && [string match "*passes very close" [.alert.r1.title cget -text]]}
    puts "   [.alert.r1.title cget -text] / [.alert.r1.body cget -text] / sound [siren::works]"
    if {$picture ne ""} { shoot [file rootname $picture]-alarm.png }
    .alert.r1.ok invoke
    check "OK answers it" {![winfo exists .alert] && $::siren::next eq "" && [dict get [lindex [lookout::alert list] 0] acknowledged]}
    check "the button of the boat is there" {$::hud::form eq "back" && [winfo ismapped .follow]}
    .follow invoke
    check "the chart follows the boat" {$::hud::form eq "on"}
    # boat.sh sends nothing more after QUIET seconds.
    set quiet [expr {[info exists env(QUIET)] ? $env(QUIET) : 8}]
    if {[wait {[string match "No position for *" [fix]]} [expr {($quiet + 12) * 1000}]]} { puts "ok      a silent source: [fix]" } else { puts "FAILED  a silent source: [fix]"; set failed 1 }
    check "the button of the boat stays, and says so" {[winfo ismapped .follow] && "unknown" in [ztk::class .follow]}
    puts "speed [.bar.numbers.speed.value cget -text], course [.bar.numbers.course.value cget -text], depth [.bar.numbers.depth.value cget -text]"
}
if {$picture ne ""} { shoot $picture }
puts [expr {$failed ? "FAILED" : "ok"}]
exit $failed
