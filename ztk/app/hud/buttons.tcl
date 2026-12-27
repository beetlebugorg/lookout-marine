# The buttons above the chart.
#
#   hud::round W ICON NAME COMMAND ?CLASS ...?    a round button with an icon
#   hud::compass W          shows north, and turns the chart back to it
#   hud::zoom W             a frame with plus and minus
#   hud::zoomcell W         the same two in a cell of the bar (hud/numbers.tcl)
#   hud::follow W           the boat in the chart: on, or "Back to boat"
#
# hud::followed SCRIPT runs SCRIPT when the form of the follow button changes.

namespace eval hud {
    # The size of a round button in theme.css
    variable size 56
    variable compass ""
    variable angle 0
    variable follow ""
    # none (no boat), on, or back
    variable form ""
    # The state of the position: none, lost, or live
    variable known ""
    variable formed ""
}

proc hud::round {w icon name command args} {
    button $w -image icon-$icon -command $command
    ztk::class $w add round {*}$args
    ztk::accessible $w -name $name
    return $w
}

proc hud::compass {w} {
    variable compass $w
    variable angle 0
    round $w north "North up" hud::North north
    $w configure -text N -compound top
    app::on $w <<LookoutView>> hud::Needle
    app::on $w <<LookoutFollow>> hud::Needle
    app::on $w <<LookoutBoat>> hud::Needle
    Needle
}

# A turned chart goes back to north. From there a press turns the chart with
# the course of the boat, when there is one.
proc hud::North {} {
    if {[::lookout::chart courseup] ne "off"} { ::lookout::chart courseup 0; ::lookout::chart northup; return }
    if {[Turned]} { ::lookout::chart northup; return }
    if {[dict get [::lookout::boat position] state] eq "live"} { ::lookout::chart courseup 1 }
}

# Only north up, from the keys and the menu
proc hud::north {} {
    ::lookout::chart courseup 0
    ::lookout::chart northup
}

proc hud::Turned {} {
    set d [expr {fmod([lindex [::lookout::chart view] 3], 360)}]
    expr {min(abs($d), 360 - abs($d)) > 0.05}
}

proc hud::Needle {} {
    variable compass
    variable angle
    set to [expr {round([lindex [::lookout::chart view] 3])}]
    if {$to != $angle} {
        set angle $to
        set a [expr {$to * acos(-1) / 180}]
        # A positive angle of the core turns the chart clockwise, seen with
        # the real core. The needle turns about the middle of its box.
        set points [concat {*}[lmap {x y} {0 -9 5 7 0 3.5 -5 7} {
            list [format %.2f [expr {12 + $x * cos($a) - $y * sin($a)}]] [format %.2f [expr {12 + $x * sin($a) + $y * cos($a)}]]
        }]]
        icon-north configure -data "M[lrange $points 0 1]L[lrange $points 2 end]z"
    }
    set turned [expr {[::lookout::chart courseup] ne "off" || [Turned]}]
    # With no live position a press does nothing, so the name has only the state.
    set live [expr {[dict get [::lookout::boat position] state] eq "live"}]
    set name [expr {$turned ? "Turn north up" : $live ? "Turn with the boat" : "North is up"}]
    if {[dict get [ztk::accessible $compass] -name] ne $name} { ztk::accessible $compass -name $name }
}

proc hud::zoom {w} {
    frame $w
    ztk::class $w add round
    foreach {id icon name steps} {in plus "Zoom in" 1 out minus "Zoom out" -1} {
        button $w.$id -image icon-$icon -width 36 -height 44 -command [list ::lookout::chart zoom $steps]
        ztk::class $w.$id add half
        ztk::accessible $w.$id -name $name
    }
    frame $w.line -height 1
    ztk::class $w.line add rule
    pack $w.in -padx 1 -pady {1 0}
    pack $w.line -fill x -padx 12
    pack $w.out -padx 1 -pady {0 1}
}

proc hud::zoomcell {w} {
    frame $w
    ztk::class $w add clear
    foreach {id icon name steps} {out minus "Zoom out" -1 in plus "Zoom in" 1} {
        button $w.$id -image icon-$icon -width 36 -height 44 -command [list ::lookout::chart zoom $steps]
        foreach class {half cell} { ztk::class $w.$id add $class }
        ztk::accessible $w.$id -name $name
        pack $w.$id -side left -expand 1
    }
}

proc hud::follow {w formed_} {
    variable follow $w
    variable form ""
    variable known ""
    variable formed $formed_
    button $w -image icon-boat -width 46 -height 46 -command {::lookout::chart follow 1}
    ztk::class $w add round
    foreach e {<<LookoutFollow>> <<LookoutBoat>>} { app::on $w $e hud::Follow }
    Follow
}

proc hud::Follow {} {
    variable follow
    variable form
    variable formed
    variable known
    # The chart cannot go to a boat that it never knew, so the button does nothing
    # then, and on a phone it is not there. When the position is lost the button stays, and a press says so.
    set state [dict get [::lookout::boat position] state]
    set new [expr {$state eq "none" ? "none" : [::lookout::chart follow] eq "off" ? "back" : "on"}]
    if {$new eq $form && $state eq $known} return
    set same [expr {$new eq $form}]
    set form $new
    set known $state
    set lost [expr {$state eq "lost"}]
    # Blue: a press brings the chart back. It is quiet while the chart follows.
    app::class $follow [expr {$new eq "back" && !$lost ? "add" : "remove"}] on
    app::class $follow [expr {$lost ? "add" : "remove"}] unknown
    $follow configure -image [expr {$lost ? "icon-noboat" : "icon-boat"}]
    if {$new eq "back"} {
        $follow configure -command {::lookout::chart follow 1}
        ztk::accessible $follow -name "Back to boat"
    } else {
        $follow configure -command {::lookout::chart follow 0}
        ztk::accessible $follow -name "Stop following the boat"
    }
    # In the bar it keeps its place, so that no number moves when a boat comes.
    $follow configure -state [expr {$new eq "none" ? "disabled" : "normal"}]
    if {$new eq "none"} { ztk::accessible $follow -name "No position of the boat" }
    if {$lost} {
        $follow configure -command { screen::note [hud::lost]; after 4000 { if {[winfo exists .note] && [string match "No position*" [.note.text cget -text]]} { screen::note "" } } }
        ztk::accessible $follow -name "The place of the boat is not known"
    }
    if {$same} return
    {*}$formed
}
