# What the checks of the features share: switches.tcl, shelf.tcl, and
# onchart.tcl. They press the controls as a finger does, with the real core.

# With ZTK_HEADLESS a timer runs at once, but the core needs the real time.
proc wait {ms} {
    set end [expr {[clock milliseconds] + $ms}]
    while {[clock milliseconds] < $end} { after 5 {incr ::tick}; vwait ::tick }
}
proc until {condition {ms 20000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { return 0 }
        wait 20
    }
    return 1
}
# The picture of the chart, after it was the same for a while. With OLD, it waits
# up to 4 s for a picture that is not OLD: the chart draws a setting a moment later.
proc picture {{name ""} {old ""}} {
    if {$old ne ""} {
        set end [expr {[clock milliseconds] + 4000}]
        while {[ztk::snapshot .chart] eq $old && [clock milliseconds] < $end} { wait 50 }
    }
    set last ""
    set same 0
    set end [expr {[clock milliseconds] + 15000}]
    while {$same < 8 && [clock milliseconds] < $end} {
        wait 25
        set new [ztk::snapshot .chart]
        if {$new eq $last && ![lookout::chart building]} { incr same } else { set same 0 }
        set last $new
    }
    if {$name ne "" && $::folder ne ""} {
        set f [open [file join $::folder $name.png] wb]
        puts -nonewline $f [binary decode base64 $last]
        close $f
    }
    return $last
}
proc show {page} { if {[page::at] ne $page} { page::open {*}$page; wait 350 } }
# Presses a control. A person scrolls with a finger to one that is below or above
# what the page shows, and so does this.
proc press {args} {
    foreach dy {0 -160 -160 -160 -160 -160 160 160 160 160 160 160 160 160} {
        if {$dy} {
            set x [expr {[winfo rootx .page.view] - [winfo rootx .] + 6}]
            set y [expr {[winfo rooty .page.view] - [winfo rooty .] + [winfo height .page.view] / 2}]
            ztk::inject . touch down 0 $x $y
            foreach part {.25 .5 .75 1} { ztk::inject . touch move 0 $x [expr {$y + $dy * $part}]; wait 16 }
            wait 120
            ztk::inject . touch up 0 $x [expr {$y + $dy}]
            wait 200
        }
        if {![catch { drive::Use {*}$args } w]} { drive::Press $w; return }
        if {![string match "a person cannot reach*" $w]} break
    }
    error $w
}
proc hide {} { page::close; until {![winfo exists .page]}; wait 60 }

# ---- A line for each feature

set bad 0
set checks 0
# Runs BODY. It gives the words of the line, and an error is a failure.
proc feature {id body} {
    incr ::checks
    if {[catch { uplevel #0 $body } said]} { incr ::bad; puts "$id FAILED [string map {\n " "} $said]" } else { puts "$id ok $said" }
}
proc need {what condition {ms 40000}} { if {![until $condition $ms]} { error "$what: nothing after $ms ms, on the screen: [join [drive::names] {, }]" } }

# ---- The chart

# The answer of a command of the core that has -command
proc ask {args} {
    set ::answered {}
    {*}$args -command {lappend ::answered}
    if {![until {$::answered ne ""} 10000]} { error "no answer to $args" }
    lassign $::answered status value
    if {$status ne "ok"} { error "$args: $value" }
    return $value
}
proc view {i} { lindex [lookout::chart view] $i }
# How far the chart is turned, from 0 to 180
proc turned {} { set d [expr {fmod([view 3] + 720, 360)}]; expr {min($d, 360 - $d)} }
# Points between two places on the screen of now
proc points {a b} {
    lassign [ask lookout::chart place 300 300] x0 y0
    lassign [ask lookout::chart place 301 300] x1 y1
    lassign $a ax ay
    lassign $b bx by
    set k [expr {cos($ay * acos(-1) / 180)}]
    expr {hypot(($bx - $ax) * $k, $by - $ay) / hypot(($x1 - $x0) * $k, $y1 - $y0)}
}
# KIND FINGER X Y ...
proc finger {args} { foreach {what id x y} $args { ztk::inject . touch $what $id $x $y }; update }
# The view, when it did not move for a second. A slow computer draws an eased zoom
# in a few steps, with a long time between two of them.
proc still {} {
    set last ""
    set since [clock milliseconds]
    set end [expr {$since + 20000}]
    while {[clock milliseconds] < min($end, $since + 1000)} {
        wait 25
        set now [lookout::chart view]
        if {$now ne $last} { set since [clock milliseconds] }
        set last $now
    }
    return $last
}
