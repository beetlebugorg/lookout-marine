# The recorder of the motions. While it is on, it keeps the box of each widget of
# the window, many times a second. `judge` reads these looks and names each part
# whose way is not even: a jump in one picture, a step back, and a way that is over
# in two or three pictures.
#
# It sees the boxes of the widgets. It does not see the chart, and not a fade or a
# move that the style sheet makes.

namespace eval smooth {
    variable on 0
    variable looks {}
    variable start 0
    variable seen 0
    # Two changes of a part that are further apart than this are two ways. Milliseconds.
    variable gap 60
    # A part may be this far off in one picture, and no further. Jeremy, 2026-12-25:
    # "or even moving 3 pixels without an animation".
    variable small 3
}

proc smooth::start {} {
    variable on 1
    variable looks {}
    variable start [clock milliseconds]
    variable seen -100
    ztk::debug trace stop
    ztk::debug trace clear
    ztk::debug trace start -kinds frame -size 4000
    Look
}

# With no display, `after` runs much faster than the clock: one look for each 4 ms of
# the clock is enough.
proc smooth::Look {} {
    variable on
    variable looks
    variable start
    variable seen
    if {!$on} return
    set now [expr {[clock milliseconds] - $start}]
    if {$now - $seen >= 4} { set seen $now; lappend looks [list $now [Named [ztk::tree .]]] }
    after 4 smooth::Look
}

# The rows of a page have a number of their own in each run (.r217). In a look they
# have their place among the rows of their parent (.row3), so two runs name them alike.
proc smooth::Named {tree} {
    set names {}
    set counts {}
    lmap row $tree {
        set w [lindex $row 0]
        set from ""
        set to ""
        foreach part [lrange [split $w .] 1 end] {
            append from .$part
            if {[regexp {^r\d+$} $part]} {
                if {![dict exists $names $from]} { dict incr counts $to; dict set names $from row[dict get $counts $to] }
                append to .[dict get $names $from]
            } else { append to .$part }
        }
        lreplace $row 0 0 [expr {$to eq "" ? "." : $to}]
    }
}

# The looks since `start`, and the pictures that the window drew in that time: each
# one with the microseconds that it took.
proc smooth::stop {} {
    variable on 0
    variable looks
    set frames [lmap r [ztk::debug trace records -kind frame] { lindex $r end-2 }]
    ztk::debug trace stop
    dict create looks $looks frames $frames
}

# A pause by the clock, as a person waits
proc smooth::wait {ms} {
    set end [expr {[clock milliseconds] + $ms}]
    while {[clock milliseconds] < $end} { set ::smooth::tick 0; after 20 {set ::smooth::tick 1}; vwait ::smooth::tick }
}

# The ways of each part in LOOKS: a dict from "WIDGET SIDE" to a list of ways, and a
# way is a list of {MS STEP VALUE}. SIDE is x, y, w, or h. The place of a part counts
# from its parent, so a part that only goes with its parent has no way of its own.
proc smooth::ways {looks} {
    variable gap
    set ways {}
    set last {}
    foreach look $looks {
        lassign $look t tree
        set at {}
        foreach row $tree { lassign $row w class x y wide high mapped; dict set at $w [list $x $y $wide $high $mapped] }
        dict for {w box} $at {
            lassign $box x y wide high mapped
            set up [expr {$w eq "." ? "" : [string range $w 0 [string last . $w]-1]}]
            if {$up eq "" && $w ne "."} { set up . }
            if {$up ne "" && [dict exists $at $up]} { set x [expr {$x - [lindex [dict get $at $up] 0]}]; set y [expr {$y - [lindex [dict get $at $up] 1]}] }
            set now [list $x $y $wide $high]
            if {$mapped && [dict exists $last $w]} {
                foreach side {x y w h} a [dict get $last $w] b $now {
                    if {$a == $b} continue
                    set key [list $w $side]
                    set all [dict getdef $ways $key {}]
                    set step [list $t [expr {$b - $a}] $b]
                    if {[llength $all] && $t - [lindex $all end end 0] <= $gap} { lset all end [concat [lindex $all end] [list $step]] } else { lappend all [list $step] }
                    dict set ways $key $all
                }
            }
            if {$mapped} { dict set last $w $now } else { dict unset last $w }
        }
        dict for {w -} $last { if {![dict exists $at $w]} { dict unset last $w } }
    }
    return $ways
}

# What is not even in LOOKS: a list of {MS KIND WIDGET SIDE WORDS}, in the order of
# the time. KIND is jump, back, or short.
proc smooth::judge {looks} {
    variable small
    set found {}
    dict for {key all} [ways $looks] {
        lassign $key w side
        foreach way $all {
            set steps [lmap s $way { lindex $s 1 }]
            set t [lindex $way 0 0]
            if {[llength $steps] == 1} {
                if {abs([lindex $steps 0]) >= $small} { lappend found [list $t jump $w $side [format "%+d in one picture" [lindex $steps 0]]] }
                continue
            }
            set words [join [lmap s [lrange $steps 0 13] { format %+d $s }] " "]
            for {set i 1} {$i < [llength $steps]} {incr i} {
                if {[lindex $steps $i] * [lindex $steps $i-1] < 0} { lappend found [list [lindex $way $i 0] back $w $side "steps $words"]; break }
            }
            set sum [tcl::mathop::+ {*}$steps]
            set first [lindex $steps 0]
            # More than a third of the way in the first picture: the eye sees a jump and then a glide.
            if {abs($sum) >= 24 && abs($first) * 3 > abs($sum)} { lappend found [list $t short $w $side [format "%+d of %+d in the first picture: %s" $first $sum $words]] }
        }
    }
    lsort -integer -index 0 $found
}

# The longest time between two pictures in FRAMES, and how many there are
proc smooth::pictures {frames} {
    if {![llength $frames]} { return {0 0} }
    list [llength $frames] [expr {[tcl::mathfunc::max {*}$frames] / 1000.0}]
}
