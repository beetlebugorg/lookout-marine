# What the checks of the features share: switches.tcl and shelf.tcl. They press
# the controls as a finger does, with the real core.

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
