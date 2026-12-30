# The buttons above the chart.
#
#   hud::round W ICON NAME COMMAND ?CLASS ...?    a round button with an icon
#   hud::compass W          shows north and which way is up. A press opens the choice (hud/top.tcl)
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
    variable turned 0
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
    button $w -image icon-north -text North -compound top -command turn::open
    ztk::class $w add end
    ztk::accessible $w -name "North is up"
    app::on $w <<LookoutView>> hud::Needle
    app::on $w <<LookoutFollow>> hud::Needle
    app::on $w <<LookoutBoat>> hud::Needle
    Needle
}

# North up, also from the keys and the menu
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
    variable turned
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
    # The word under the needle says which way is up.
    lassign [dict get {north {North "North is up"} course {Course "The course is up"} heading {Heading "The heading is up"} "" {Turned "The chart is turned"}} [turn::now]] word name
    # With no words at the buttons it comes back on a turned chart, as the sign alone is easy to miss.
    variable narrow
    if {$narrow || ($word eq "North" && ![words])} { set word "" }
    Set $compass -text $word
    Set $compass -compound [expr {$word eq "" ? "none" : "top"}]
    # A person took it out, and the chart turned, or north is up again.
    set out [expr {"nonorth" in [marks] && [Turned]}]
    if {$out != $turned} { set turned $out; after idle { set ::screen::form ""; screen::layout } }
    if {[dict get [ztk::accessible $compass] -name] ne $name} { ztk::accessible $compass -name $name }
}

proc hud::zoomcell {w} {
    frame $w
    ztk::class $w add clear
    foreach {id icon name steps} {out minus "Zoom out" -1 in plus "Zoom in" 1} {
        button $w.$id -image icon-$icon -width 36 -height 44 -command [list hud::Zoom $steps]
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
    button $w -image icon-boat -text Boat -command {::lookout::chart follow 1}
    ztk::class $w add end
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
        ztk::accessible $follow -name "Boat position unknown"
    }
    if {$same} return
    {*}$formed
}
