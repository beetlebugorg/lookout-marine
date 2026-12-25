# A demo plays with the real core, its boat sails, and a real touch ends both.
# It needs a display, because the time of a window with none is not real:
#
#   xvfb-run -a zig-out/bin/lookout test/core/demo.tcl CHART
#
# CHART has the waters of Annapolis (US5MD1MC).

set here [file dirname [file normalize [info script]]]
set argv [list [file join $here ../../demo/annapolis.demo] -again -finger {*}$argv]
source [file join $here ../../demo/play.tcl]
wm minsize . 320 400
wm geometry . 400x700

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

foreach f [lsort [glob [file join $here ../../demo/*.demo]]] {
    check "each step of [file tail $f] is right" [expr {![catch { demo::Read $f } e]}]
}

check "the demo begins" [until {[winfo exists .demomark]}]
# What the sign lies on. It has a tenth of a second to go out of the way.
proc signed {} {
    if {![winfo exists .demomark]} return
    lassign [list [winfo x .demomark] [winfo y .demomark]] x y
    lmap w [winfo children .] {
        if {$w in {.chart .ripple .rest .splash} || [string match .demo* $w] || ![winfo ismapped $w]} continue
        set left [expr {[winfo rootx $w] - [winfo rootx .]}]
        set top [expr {[winfo rooty $w] - [winfo rooty .]}]
        if {$x >= $left + [winfo width $w] || $x + [winfo width .demomark] <= $left || $y >= $top + [winfo height $w] || $y + [winfo height .demomark] <= $top} continue
        set w
    }
}
set covered {}
set before {}
proc watch {} {
    set now [signed]
    foreach w $now { if {$w in $::before && $w ni $::covered} { lappend ::covered $w } }
    set ::before $now
    after 200 watch
}
watch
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
# A demo that sets something, as depth.demo does
set mine [lookout::mariner get]
lookout::mariner set soundings on safety-depth 3
# A tap on the report is the last thing before the demo begins again.
check "the demo opens a report" [until {[pick::shown]} 40]
check "it closes the report" [until {![pick::shown]}]
check "the sign of the demo covers nothing on its way" [expr {$covered eq ""}]
set last $demo::line
check "it begins again" [until {$demo::line < $last} 90]
check "with the settings of the person" [expr {[lookout::mariner get] eq $mine}]
# The screen comes to rest between two steps (app/rest.tcl).
proc rest::Full {} { return 1 }
# It rests only within a "wait" of the demo, and some are shorter than a second. So
# it has to look more often than each 5 seconds, or it comes to rest by luck.
set rest::every 300
rest::watch 2000
check "a demo comes to rest" [until {[rest::state] eq "rest"} 40]
set last $demo::line
check "only the chart, its scale, and the numbers are there" [until {![pick::shown] && [winfo ismapped .bar] && ![winfo ismapped .bar.turn]} 2]
check "the chart follows the boat" [until {[lookout::chart follow]} 5]
set was [lookout::boat position]
set sign [list [winfo x .demomark] [winfo y .demomark]]
until 0 8
check "the sign goes along with the card" [expr {[list [winfo x .demomark] [winfo y .demomark]] ne $sign && [signed] eq ""}]
check "the boat sails on, and no finger is on the glass" [expr {[rest::state] eq "rest" && $demo::line == $last && ![dict size $demo::down] && [lookout::boat position] ne $was}]
rest::watch 0
check "after the rest it begins again" [until {$demo::line < $last && [rest::state] eq "chart"} 10]
lookout::mariner set soundings on
until {[dict size $demo::down]}

ztk::inject . touch down 0 100 150
check "a real touch ends the demo" [expr {!$demo::playing && ![winfo exists .demomark] && ![winfo exists .demofinger90]}]
check "the settings of the person are back" [expr {[lookout::mariner get] eq $mine}]
check "no finger of the demo is left on the chart" [expr {[dict keys $chart::fingers] eq "0"}]
check "the boat is gone" [until {[info exists ended]} 3]
check "and nobody can connect to it" [catch { socket 127.0.0.1 10110 }]
set was [lookout::chart view]
foreach x {120 140 160} { ztk::inject . touch move 0 $x 170; until 0 .05 }
until 0 .2
ztk::inject . touch up 0 160 170
check "the same touch moves the chart" [until {[lookout::chart view] ne $was} 3]
# A slow move is no long press, which opens the menu of the chart.
wm geometry . 360x640
until 0 1
lassign [lookout::chart view] lon lat zoom
set moved 0
set menus 0
bind .chart <<ChartMenu>> {+incr menus}
set to [expr {$lat + 240 * 360 / (256 * 2 ** $zoom) * cos($lat * acos(-1) / 180)}]
coroutine mover apply {{lat lon} { demo::do-move $lat $lon 6; set ::moved 1 }} $to $lon
until {$moved} 10
lassign [demo::Away $to $lon] x y
check "a slow move brings the place to the middle, [format %.0f [expr {hypot($x, $y)}]] points beside it" [expr {hypot($x, $y) < 30}]
check "and opens no menu" [expr {$menus == 0}]

# In a window this wide the two fingers begin 420 points apart, a whole number.
wm geometry . 1024x768
until 0 1
foreach by {-1 1} {
    set was [lindex [lookout::chart view] 2]
    set zoomed 0
    coroutine zoomer apply {by { demo::do-zoom $by 1; set ::zoomed 1 }} $by
    until {$zoomed} 5
    until 0 .5
    set now [lindex [lookout::chart view] 2]
    check "two fingers zoom by $by, from [format %.2f $was] to [format %.2f $now]" [expr {abs($now - $was - $by) < .1}]
}

exit $failed
