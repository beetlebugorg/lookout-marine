# The work of the app, as a thin line at the top edge of the bar: the picture of
# the chart is not whole yet, or the app makes charts ready.
#
#   hud::work W                  makes the line, as a frame that is always there
#   hud::working WHO SHARE       WHO works now. SHARE is how much is done, from 0
#                                to 1, or -1 when nobody knows. "" ends the work
#
# The line has its place at all times, so nothing moves by it. Work of a moment
# does not show, and between two works it stays: it never blinks.

namespace eval hud {
    variable work ""
    # WHO to SHARE
    variable busywith {}
    variable worked 0
    # The milliseconds before it shows, and before it goes
    variable workwaits {1000 2000}
    variable workturn ""
}

proc hud::work {w} {
    variable work $w
    variable busywith {}
    variable worked 0
    variable workturn ""
    after cancel hud::Work
    frame $w -height 3
    ztk::class $w add work
    frame $w.done
    ztk::class $w.done add done
    ztk::accessible $w -role progressbar -name "Nothing to do"
}

proc hud::working {who share} {
    variable work
    variable busywith
    variable worked
    variable workwaits
    variable workturn
    if {![winfo exists $work]} return
    if {$share eq ""} { dict unset busywith $who } else { dict set busywith $who $share }
    set want [expr {[dict size $busywith] > 0}]
    if {$want == $worked} { after cancel $workturn; set workturn "" } elseif {$workturn eq ""} {
        set workturn [after [lindex $workwaits $worked] hud::Work]
    }
    if {$worked} Share
}

proc hud::Work {} {
    variable work
    variable worked
    variable workturn ""
    if {![winfo exists $work]} return
    set worked [expr {!$worked}]
    ztk::class $work [expr {$worked ? "add" : "remove"}] on
    if {$worked} Share else {
        place forget $work.done
        ztk::accessible $work -name "Nothing to do"
    }
}

# The charts that the app makes ready go before the picture of the chart. With
# no work left the line stands as it was until it goes.
proc hud::Share {} {
    variable work
    variable busywith
    if {$busywith eq ""} return
    set share [tcl::mathfunc::max {*}[dict values $busywith]]
    if {$share < 0} { place forget $work.done } else { place $work.done -x 0 -y 0 -relheight 1 -relwidth $share }
    set name [expr {$share < 0 ? "Drawing the chart" : "Getting charts ready, [expr {round($share * 100)}] percent"}]
    if {[dict get [ztk::accessible $work] -name] ne $name} { ztk::accessible $work -name $name }
}
