# What moves when a person uses one control: the place and the size of each widget
# before and after, for shift.test and for the list of the faults.
#
#   shift::map                    each widget that shows: PATH {X Y W H TEXT}
#   shift::moved A B              what is in both and has another place or size:
#                                 {PATH {DX DY DW DH} WORDS}. A part that only goes with
#                                 its parent is not named again
#   shift::each STATE SIZE        each control of one state: a hover, the focus, a press, and
#                                 the way back, as {WHAT CONTROL MOVED ...}

source [file join [file dirname [file normalize [info script]]] states.tcl]

namespace eval shift { variable least 1 }

proc shift::Text {w} { if {[catch {$w cget -text} t]} { return "" }; return $t }

proc shift::map {} {
    set out {}
    foreach w [shown] {
        # What is scrolled or cut away stands nowhere for a person.
        if {[winfo width $w] < 2 || [winfo height $w] < 2} continue
        dict set out $w [list [winfo rootx $w] [winfo rooty $w] [winfo width $w] [winfo height $w] [Text $w]]
    }
    return $out
}

proc shift::Delta {a b} { lmap x [lrange $a 0 3] y [lrange $b 0 3] { expr {$y - $x} } }

proc shift::moved {a b} {
    variable least
    set out {}
    dict for {w was} $a {
        if {![dict exists $b $w]} continue
        set now [dict get $b $w]
        set d [Delta $was $now]
        if {[tcl::mathfunc::max {*}[lmap x $d {expr {abs($x)}}]] < $least} continue
        # The place in its parent counts, so a panel that glides away is one line.
        set up [winfo parent $w]
        if {$up ne "." && [dict exists $a $up] && [dict exists $b $up]} {
            set p [Delta [dict get $a $up] [dict get $b $up]]
            if {[lrange $d 0 1] eq [lrange $p 0 1] && [lrange $d 2 3] eq {0 0}} continue
        }
        lappend out [list $w $d [expr {[lindex $was 4] eq [lindex $now 4] ? "" : "its text changed"}]]
    }
    return $out
}

proc shift::Start {state size} {
    lassign $state name sees script core
    foreach {variable value} {::charts::failed {} ::chart::loose {} ::table::patience 1500 ::depths::typed "" ::depths::half {} ::page::guide {} ::noaa::agreed 0} { set $variable $value }
    foreach row [ztk::tree .] { lassign $row m class; if {$class eq "Menu" && [winfo exists $m] && [winfo ismapped $m]} { $m unpost } }
    splash::End
    screen_on phone {*}$core
    set ::drive::touch 0
    wm geometry . $size
    drive::Settle
    uplevel #0 $script
    drive::Settle
}

# What the pointer and the focus can reach now
proc shift::Reach {} {
    lmap {w role} [controls] {
        if {$role ni $::pressed || [drive::Why $w] ne "" || [drive::Option $w -state] eq "disabled"} continue
        set w
    }
}
proc shift::Point {w} { lassign [drive::Middle $w] top x y; ztk::inject $top motion $x $y; drive::Settle }

proc shift::each {state size} {
    set out {}
    Start $state $size
    set all [Reach]
    # A hover and a focus change nothing, so they need no new start.
    set a [map]
    foreach w $all {
        if {![winfo exists $w]} continue
        set name [drive::Name $w]
        foreach {what do} [list hover [list shift::Point $w] focus "focus [list $w]; drive::Settle"] {
            if {[catch $do why]} { lappend out [list error $name "$what: $why"]; continue }
            set m [moved $a [map]]
            if {$m ne ""} { lappend out [list $what $name $m]; set a [map] }
        }
    }
    foreach w $all {
        # The name for a fault: the control can be gone by then.
        set name $w
        if {[catch {
            Start $state $size
            if {![winfo exists $w] || [drive::Why $w] ne ""} continue
            set name [drive::Name $w]
            Point $w
            set a [map]; set names [drive::names]
            drive::Press $w
            set b [map]
            set m [lmap x [moved $a $b] { if {[lindex $x 0] eq $w || [string match $w.* [lindex $x 0]]} continue; set x }]
            if {$m ne ""} { lappend out [list press $name $m] }
            # The way back: a new control with "Close", else the same control once more.
            set close [lmap n [drive::names] { if {$n in $names || ![regexp {^Close( |$)} $n]} continue; set n }]
            if {[llength $close] == 1} { drive::click [lindex $close 0]; set back close
            } elseif {[winfo exists $w] && [drive::Why $w] eq "" && [drive::Role $w] in {{check box} button}} { drive::Press $w; set back again
            } else continue
            set c [map]
            set gone [lmap k [dict keys $a] { if {[dict exists $c $k]} continue; set k }]
            set new [lmap k [dict keys $c] { if {[dict exists $a $k]} continue; set k }]
            set m [moved $a $c]
            # Not the way back, such as "more": other parts are there
            if {$back eq "again" && ($gone ne "" || $new ne "")} continue
            if {$m ne "" || $gone ne "" || $new ne ""} { lappend out [list $back $name $m [llength $gone] [llength $new]] }
        } why opt]} { if {[dict get $opt -code] == 1} { lappend out [list error $name $why] } }
    }
    return $out
}
