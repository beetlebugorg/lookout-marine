# The tip: what a vessel or another symbol of a plugin says, while the pointer
# of a mouse rests on it. A click opens the card with the same data
# (pick/report.tcl). It asks again each second, so it goes when the vessel does.

namespace eval tip {
    variable next ""
    variable turn 0
    # Where the pointer rests
    variable at ""
}

proc tip::open {} {
    bind .chart <<ChartHover>> {+tip::Rest %x %y}
    foreach event {<<ChartMoved>> <<ChartTap>> <Leave>} { bind .chart $event +tip::close }
}

proc tip::Rest {x y} {
    variable at
    variable next
    # Small moves on the same vessel leave the tip where it is.
    if {[winfo exists .tip] && hypot($x - [lindex $at 0], $y - [lindex $at 1]) < 12} return
    close
    set at [list $x $y]
    set next [after 200 tip::Ask]
}

proc tip::Ask {} {
    variable at
    variable turn
    ::lookout::pick symbol {*}$at -command [list tip::Got [incr turn]]
}

proc tip::Got {mine status value args} {
    variable turn
    variable next
    if {$mine != $turn} return
    # The card says it already.
    if {$status ne "ok" || $value eq "" || ([pick::shown] && [dict get $value id] eq $::pick::symbol)} { close; return }
    Show [pick::Thing $value]
    set next [after 1000 tip::Ask]
}

proc tip::Show {thing} {
    variable at
    if {![winfo exists .tip]} {
        frame .tip
        ztk::class .tip add card
        foreach {part side} {title left names left values right} {
            label .tip.$part -justify $side
            ztk::class .tip.$part add tip$part
            chart::over .tip.$part
        }
        chart::over .tip
        grid .tip.title -row 0 -column 0 -columnspan 2 -sticky w -padx $::screen::inside -pady {15 4}
        grid .tip.names -row 1 -column 0 -sticky nw -padx [list $::screen::inside 16] -pady {0 15}
        grid .tip.values -row 1 -column 1 -sticky ne -padx [list 0 $::screen::inside] -pady {0 15}
    }
    set rows [dict get $thing rows]
    .tip.title configure -text [dict get $thing title] -wraplength 260
    .tip.names configure -text [join [lmap r $rows { dict get $r label }] \n]
    .tip.values configure -text [join [lmap r $rows { dict get $r value }] \n]
    update idletasks
    # Right of the pointer and below it, or on the other side at an edge
    lassign $at x y
    set w [winfo reqwidth .tip]
    set h [winfo reqheight .tip]
    set left [expr {$x + 20 + $w > [winfo width .] - 8 ? $x - 20 - $w : $x + 20}]
    set top [expr {$y + 20 + $h > [winfo height .] - 8 ? $y - 20 - $h : $y + 20}]
    place .tip -x [expr {round(max(8, $left))}] -y [expr {round(max(8, $top))}]
    raise .tip
}

proc tip::close {} {
    variable next
    variable turn
    after cancel $next
    incr turn
    destroy .tip
}
