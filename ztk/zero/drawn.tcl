# The chart that tile57 drew as triangles, in the place of the core.
#
#   ::lookout::view W        the chart widget, a canvas of ztk
#   ::lookout::chart ...     pan, zoom, fling, view, scale, as the core has them
#
# The file is a region of `tile57 drawing --area`. `drawing.tcl` and `region.tcl`
# of tile57 read it and load the blocks near the screen. The chart is sharp at
# each zoom: its areas and lines are shapes, not pictures.
# Not for navigation.

namespace eval drawn {
    variable w "" r "" first {} scheme day
    # The zoom that an eased step goes to, or "" when none runs
    variable goal ""
    variable motion "" told ""
    # The factor that the ground has gone ahead of the signs and the texts in an
    # eased step, or 1
    variable ahead 1.0
    # The places that the chart keeps, NAME to {LON LAT}
    variable pinned {}
}

proc drawn::open {file lon lat zoom} {
    variable r [drawing::read $file]
    variable first [list $lon $lat $zoom]
}

proc drawn::World {lon lat} {
    set r [expr {$lat * acos(-1) / 180}]
    list [expr {($lon + 180) / 360.0}] [expr {(1 - log(tan($r) + sqrt(tan($r) * tan($r) + 1)) / acos(-1)) / 2}]
}
proc drawn::Place {x y} {
    list [expr {$x * 360.0 - 180}] [expr {atan(sinh(acos(-1) * (1 - 2 * $y))) * 180 / acos(-1)}]
}

proc drawn::view {path} {
    variable w $path
    variable r
    variable first
    variable scheme
    canvas $w -highlightthickness 0 -borderwidth 0 -confine 0
    # A ztk that can draw the edges in the quickest way of the device does so.
    catch { $w configure -edges fast }
    region::open $w $r $scheme
    region::goto $w {*}$first
    # Signs, texts, and patterns go out of sight for an eased step (`Ground`).
    $w layer create patterns
    $w layer create marks
    $w layer current default
    # The middle of the chart stays in the middle of a window of a new size.
    bind $w <Configure> {+region::view %W; drawn::Tell}
    return $w
}

# The middle of the chart in the square 0 to 1 of the world, and the zoom.
proc drawn::Middle {} {
    variable w
    list $::region::s($w,x) $::region::s($w,y) $::region::s($w,zoom)
}
# The smallest and the largest zoom of the chart.
proc drawn::Range {} {
    variable w
    set zooms $::region::s($w,zooms)
    list [expr {[lindex $zooms 0] - 0.5}] [expr {[lindex $zooms end] + 1.0}]
}

# The point of the window of a place.
proc drawn::Point {lon lat} {
    variable w
    lassign [Middle] x y z
    lassign [World $lon $lat] px py
    set n [expr {256.0 * 2.0 ** $z}]
    list [expr {($px - $x) * $n + [winfo width $w] / 2.0}] [expr {($py - $y) * $n + [winfo height $w] / 2.0}]
}
# The place of a point of the window.
proc drawn::at {px py} {
    variable w
    lassign [Middle] x y z
    set n [expr {256.0 * 2.0 ** $z}]
    Place [expr {$x + ($px - [winfo width $w] / 2.0) / $n}] [expr {$y + ($py - [winfo height $w] / 2.0) / $n}]
}

proc drawn::scheme {name} {
    variable scheme
    variable w
    if {$name ni {day dusk night}} { set name night }
    if {$name eq $scheme} return
    set scheme $name
    if {$w ne "" && [winfo exists $w]} { Rest; region::palette $w $name; Tell }
}

proc drawn::pan {dx dy} {
    variable w
    Rest
    region::pan $w $dx $dy
    Tell
}

# A whole step of a button goes to a whole zoom, where each line has its exact
# width: from 13.4 one step in is 14, and one step out is 13.
proc drawn::zoom {steps {at ""} {ease 1}} {
    variable w
    variable goal
    variable motion
    if {$at eq ""} { set at [list [expr {[winfo width $w] / 2.0}] [expr {[winfo height $w] / 2.0}]] }
    after cancel $motion
    set z [lindex [Middle] 2]
    if {$ease && $steps == round($steps)} {
        set from [expr {$goal ne "" ? $goal : $z}]
        set to [expr {($steps > 0 ? floor($from + 0.25) : ceil($from - 0.25)) + $steps}]
    } else {
        set to [expr {$z + $steps}]
    }
    lassign [Range] low high
    set to [expr {min(max($to, $low), $high)}]
    if {$ease} { set goal $to; Ease $to $at [clock milliseconds] $z } else { set goal ""; Rest; To $to $at }
}
proc drawn::Ease {to at start from} {
    variable motion
    variable goal
    set t [expr {min(1.0, ([clock milliseconds] - $start) / 200.0)}]
    Ground [expr {$t == 1 ? $to : $from + ($to - $from) * (1 - (1 - $t) ** 3)}] $at
    if {$t < 1} { set motion [after 8 [list drawn::Ease $to $at $start $from]] } else { set goal ""; Rest }
}
# One frame of an eased step: only the ground goes to the zoom TO. The signs, the
# texts, and the patterns are out of sight until the step ends, as a move of each
# of them in each frame costs more than the frame has.
proc drawn::Ground {to at} {
    variable w
    variable ahead
    upvar #0 ::region::s s
    if {$ahead == 1.0} {
        $w layer set patterns patterns
        $w layer set signs marks
        $w layer set names marks
        $w layer configure patterns -visible 0
        $w layer configure marks -visible 0
    }
    set f [expr {2.0 ** ($to - $s($w,zoom))}]
    set world [expr {256.0 * 2 ** $s($w,zoom)}]
    foreach k {x y} p $at size [list [winfo width $w] [winfo height $w]] {
        set s($w,$k) [expr {$s($w,$k) + ($p - $size / 2.0) * (1 - 1 / $f) / $world}]
    }
    set s($w,zoom) $to
    set ahead [expr {$ahead * $f}]
    if {$ahead == 1.0} { set ahead 1.0000001 }
    foreach key $s($w,blocks) { region::place $w $key }
    region::view $w
    Tell
}
# The signs, the texts, and the patterns come to where the ground is, and show.
proc drawn::Rest {} {
    variable w
    variable ahead
    if {$ahead == 1.0} return
    upvar #0 ::region::s s
    set s($w,level) [region::nearest $s($w,zooms) $s($w,zoom)]
    drawing::zoom $w $ahead 0 0
    set ahead 1.0
    $w layer configure patterns -visible 1
    $w layer configure marks -visible 1
    region::look $w
    Tell
}
# The place under AT stays there.
proc drawn::To {to at} {
    variable w
    region::zoom $w [expr {2.0 ** ($to - [lindex [Middle] 2])}] {*}$at
    Tell
}

# A glide of the speed VX VY in points in a second, as the one of the core.
proc drawn::fling {vx vy} {
    variable motion
    variable goal ""
    after cancel $motion
    Rest
    if {$vx == 0 && $vy == 0} return
    Glide $vx $vy [clock milliseconds] 0 0
}
proc drawn::Glide {vx vy start gx gy} {
    variable motion
    set t [expr {([clock milliseconds] - $start) / 1000.0}]
    set k [expr {0.32 * (1 - exp(-$t / 0.32))}]
    pan [expr {$vx * $k - $gx}] [expr {$vy * $k - $gy}]
    if {hypot($vx, $vy) * exp(-$t / 0.32) > 12} {
        set motion [after 8 [list drawn::Glide $vx $vy $start [expr {$vx * $k}] [expr {$vy * $k}]]]
    }
}

# A place near the screen comes by a move, so that the chart stays on the screen.
# A far one starts with an empty chart.
proc drawn::go {lon lat args} {
    variable w
    variable motion
    variable goal ""
    after cancel $motion
    Rest
    lassign [Middle] x y z
    lassign [Range] low high
    set to [expr {[dict exists $args -zoom] ? min(max([dict get $args -zoom], $low), $high) : $z}]
    lassign [World $lon $lat] px py
    set n [expr {256.0 * 2.0 ** $z}]
    set dx [expr {($x - $px) * $n}]
    set dy [expr {($y - $py) * $n}]
    if {abs($dx) > 3 * [winfo width $w] || abs($dy) > 3 * [winfo height $w] || abs($to - $z) > 2} {
        region::goto $w $lon $lat $to
    } else {
        region::pan $w $dx $dy
        if {$to != $z} { region::zoom $w [expr {2.0 ** ($to - $z)}] [expr {[winfo width $w] / 2.0}] [expr {[winfo height $w] / 2.0}] }
    }
    Tell
}

# 1 when the middle of the window is on a chart.
proc drawn::covered {} {
    variable w
    variable r
    lassign [Middle] x y
    set level $::region::s($w,level)
    set n [expr {256.0 * 2 ** $level / $::region::side}]
    dict exists $r block [list $level [expr {int(floor($x * $n))}] [expr {int(floor($y * $n))}]]
}

# The screens hear of a move at most 12 times in a second.
proc drawn::Tell {} {
    variable told
    if {$told eq ""} { set told [after 80 { set drawn::told ""; event generate . <<LookoutView>> }] }
}

proc drawn::scale {} {
    variable w
    region::scale $w [lindex [Middle] 2]
}

proc drawn::chart {verb args} {
    variable w
    switch $verb {
        pan { pan {*}$args }
        fling { fling {*}$args }
        zoom {
            set o [dict merge {-at {} -ease 1} [lrange $args 1 end]]
            zoom [lindex $args 0] [dict get $o -at] [dict get $o -ease]
        }
        go { go {*}$args }
        fit { go -76.4767 38.9763 -zoom 12 }
        view { lassign [Middle] x y z; return [list {*}[Place $x $y] $z 0] }
        scale { return [scale] }
        overscale { return [expr {max(1.0, 2.0 ** ([lindex [Middle] 2] - [lindex $::region::s($w,zooms) end]))}] }
        place { {*}[lindex $args end] ok [at [lindex $args 0] [lindex $args 1]] }
        state { return open }
        follow - courseup { if {$args eq ""} { return off } }
        building - withdrawn - remembered { return 0 }
        pin { dict set ::drawn::pinned [lindex $args 0] [lrange $args 1 2] }
        unpin { dict unset ::drawn::pinned [lindex $args 0] }
        pins { return [concat {*}[lmap {name place} $::drawn::pinned { list $name [Point {*}$place] }]] }
        water { {*}[lindex $args end] ok [ask::water {*}[lrange $args 0 2]] }
    }
    return
}
