# The recorder of the motions. While it is on, it keeps the box of each widget of
# the window, many times a second. `judge` reads these looks and names each part
# whose way is not even: a jump in one picture, a step back, a stall in the middle,
# a step far larger than its neighbors, a jump at the end, a part that showed at
# its last place before it came in, a turn that snapped around in one picture, and
# a way that is over in two or three pictures.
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
    # A way with no change for this many milliseconds, while it still has steps to
    # come, stalled in the middle. Milliseconds.
    variable hold 30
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
    if {$now - $seen >= 4} { set seen $now; lappend looks [list $now [Named [ztk::tree .]] [dict get [ztk::debug trace status] count]] }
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
    set all [ztk::debug trace records -kind frame]
    set frames [lmap r $all { lindex $r end-2 }]
    # The time at which each picture began, in milliseconds.
    set times [lmap r $all { expr {[lindex $r 9] / 1000.0} }]
    ztk::debug trace stop
    dict create looks $looks frames $frames times $times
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
# the time. KIND is jump, back, lurch, short, hold, endjump, pop, or turn. The rule
# of each is in RULES.md; `rule.tcl` beside this file proves each one.
proc smooth::judge {looks} {
    variable small
    variable hold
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
            # A step in the middle that is far larger than its way allows: more than a
            # third of a way of six steps or more, or four times the step before it. The eye sees
            # a part that stands and then jumps. Iris found that no rule saw it.
            for {set i 1} {$i < [llength $steps]} {incr i} {
                set s [expr {abs([lindex $steps $i])}]
                set before [expr {abs([lindex $steps $i-1])}]
                if {$s >= 8 && (([llength $steps] >= 6 && $s * 3 > abs($sum)) || $s > 4 * max($before, 2))} {
                    lappend found [list [lindex $way $i 0] lurch $w $side [format "%+d in one picture in the middle: %s" [lindex $steps $i] $words]]
                    break
                }
            }
            set first [lindex $steps 0]
            # More than a third of the way in the first picture: the eye sees a jump and then a glide.
            if {abs($sum) >= 24 && abs($first) * 3 > abs($sum)} { lappend found [list $t short $w $side [format "%+d of %+d in the first picture: %s" $first $sum $words]] }
            # A picture where nothing moves in the middle: a long time between two
            # changes while the way still has more of them after.
            for {set i 1} {$i < [llength $way]} {incr i} {
                set dt [expr {[lindex $way $i 0] - [lindex $way $i-1 0]}]
                if {$dt >= $hold} { lappend found [list [lindex $way $i 0] hold $w $side [format "%d ms with no motion in the middle: %s" $dt $words]]; break }
            }
            # An end with a jump: the last step is far larger than the one before it.
            set n [llength $steps]
            if {$n >= 3} {
                set last [lindex $steps end]
                set before [lindex $steps end-1]
                if {abs($last) >= 4 * max(abs($before), 2) && abs($last) >= 4} { lappend found [list [lindex $way end 0] endjump $w $side [format "%+d at the end after %+d: %s" $last $before $words]] }
            }
            # A part that shows at its last place before it comes in: the first
            # recorded value is already where the way ends, and the way then went
            # away from there by more than a hair, so it was seen at its last
            # place before it came in.
            if {[llength $steps] >= 2} {
                set endval [lindex $way end 2]
                set away 0
                foreach s $way { set away [expr {max($away, abs([lindex $s 2] - $endval))}] }
                # Or it stood at its last place, went away in its first step, and
                # then came in: that is what a person sees as a page that shows
                # before it comes.
                set stood [expr {[lindex $way 0 2] - [lindex $steps 0]}]
                set left [expr {[llength $steps] >= 3 && abs($stood - $endval) <= $small && abs([lindex $steps 0]) * 3 >= $away * 2}]
                if {($left || abs([lindex $way 0 2] - $endval) <= $small) && $away >= 8} {
                    lappend found [list $t pop $w $side [format "it is at its last place (%d) in the first picture: %s" $endval $words]]
                }
            }
            # A turn in the middle that does not begin where the card is: a way
            # that turns in one picture while it runs fast, so it snapped around
            # instead of turning from where it was.
            for {set i 1} {$i < [llength $steps]} {incr i} {
                if {[lindex $steps $i] * [lindex $steps $i-1] < 0} {
                    if {abs([lindex $steps $i]) >= 8 && abs([lindex $steps $i-1]) >= 8} { lappend found [list [lindex $way $i 0] turn $w $side [format "it turns %+d after %+d: %s" [lindex $steps $i] [lindex $steps $i-1] $words]] }
                    break
                }
            }
        }
    }
    lsort -integer -index 0 $found
}

# With a true window a motion has one step for each picture of the screen, so its
# pictures come at one beat. TIMES has the begin of each picture. Gives the ways of
# LOOKS whose pictures do not: {MS beat WIDGET SIDE WORDS}. A timer that knows
# nothing of the screen gives 6 to 18 ms on a screen with 7 ms for a picture.
proc smooth::beat {looks times} {
    set found {}
    set count {}
    foreach look $looks { dict set count [lindex $look 0] [lindex $look 2] }
    dict for {key all} [ways $looks] {
        lassign $key w side
        foreach way $all {
            if {[llength $way] < 6} continue
            set from [dict get $count [lindex $way 0 0]]
            set to [dict get $count [lindex $way end 0]]
            set at [lrange $times $from [expr {$to - 1}]]
            if {[llength $at] < 5} continue
            set gaps {}
            for {set i 1} {$i < [llength $at]} {incr i} { lappend gaps [expr {[lindex $at $i] - [lindex $at $i-1]}] }
            set low [tcl::mathfunc::min {*}$gaps]
            set high [tcl::mathfunc::max {*}$gaps]
            if {$high > 1.5 * $low + 1} { lappend found [list [lindex $way 0 0] beat $w $side [format "its pictures come %.0f to %.0f ms apart" $low $high]] }
        }
    }
    lsort -integer -index 0 $found
}

# The longest time between two pictures in FRAMES, and how many there are
proc smooth::pictures {frames} {
    if {![llength $frames]} { return {0 0} }
    list [llength $frames] [expr {[tcl::mathfunc::max {*}$frames] / 1000.0}]
}
