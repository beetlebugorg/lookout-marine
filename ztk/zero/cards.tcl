# Charts that were drawn before, in the place of the core.
#
#   ::lookout::view W        the chart widget, a canvas of ztk
#   ::lookout::chart ...     pan, zoom, fling, view, scale, as the core has them
#
# A folder charts/SCHEME/ZOOM/X_Y.webp (or .png) has the tiles of 256 points, by
# the numbers of the web Mercator grid. The canvas shows the tiles of one zoom, at a scale from
# 0.6 to 1.8. A tile that is missing loads between two frames, the nearest one
# first, and each picture stays in memory until 70 of them are there.

namespace eval cards {
    variable home "" w "" scheme day
    # The middle of the chart in the square 0 to 1 of the world, and the zoom
    variable x 0.0 y 0.0 z 13.0 level 13
    # The corner of the widget that the items stand for, in points of the level
    variable ax 0.0 ay 0.0
    # Tiles in the canvas: X_Y to item. Pictures: SCHEME/ZOOM/X_Y to image, oldest first
    variable items {} pictures {} there {}
    variable levels {11 17} zooms {11 17}
    # The whole zoom that the chart stands at, or goes to. A picture is sharp only
    # there, one point of it on one of the screen.
    variable goal 13
    variable timer "" told "" motion "" settle ""
    variable frames 0 loads 0
    # Where no chart is: the gray of S-52 for no data, NODTA, and no color of land
    variable empty
    array set empty {day #93aebb night #252d31}
}

proc cards::open {folder lon lat zoom} {
    variable home $folder
    variable z [expr {round($zoom)}]
    variable level $z
    variable goal $z
    variable there
    variable x
    variable y
    variable levels
    variable zooms
    lassign [World $lon $lat] x y
    set all {}
    foreach s {day night} {
        foreach f [glob -nocomplain -directory $folder/$s -types d *] {
            lappend all [file tail $f]
            foreach t [glob -nocomplain -tails -directory $f *.png *.webp] { dict set there $s/[file tail $f]/[file rootname $t] [file extension $t] }
        }
    }
    if {[llength $all]} {
        set all [lsort -integer $all]
        set levels [list [lindex $all 0] [lindex $all end]]
        set zooms $levels
    }
}

proc cards::World {lon lat} {
    set r [expr {$lat * acos(-1) / 180}]
    list [expr {($lon + 180) / 360.0}] [expr {(1 - log(tan($r) + sqrt(tan($r) * tan($r) + 1)) / acos(-1)) / 2}]
}
proc cards::Place {x y} {
    list [expr {$x * 360.0 - 180}] [expr {atan(sinh(acos(-1) * (1 - 2 * $y))) * 180 / acos(-1)}]
}

proc cards::view {path} {
    variable w $path
    canvas $w -highlightthickness 0 -borderwidth 0 -confine 0 -background $::cards::empty(day)
    bind $w <Configure> { cards::Show 1 }
    return $w
}

# Points of the level for a point of the window.
proc cards::Factor {} {
    variable z
    variable level
    expr {2.0 ** ($z - $level)}
}
proc cards::Size {} { variable level; expr {256.0 * (1 << $level)} }

# The places that the chart keeps, NAME to {LON LAT}
set ::cards::pinned {}

# The point of the window of a place, and how far north it is on the chart
proc cards::Point {lon lat} {
    set w [winfo width .chart]
    set h [winfo height .chart]
    lassign [at 0 0] west north
    lassign [at $w $h] east south
    set top [North $north]
    list [expr {($lon - $west) / ($east - $west) * $w}] [expr {($top - [North $lat]) / ($top - [North $south]) * $h}]
}
proc cards::North {lat} {
    set t [expr {tan($lat * 0.0174532925)}]
    expr {log($t + sqrt($t * $t + 1))}
}

# The place of a point of the window.
proc cards::at {px py} {
    variable w
    variable x
    variable y
    variable z
    set n [expr {256.0 * 2.0 ** $z}]
    Place [expr {$x + ($px - [winfo width $w] / 2.0) / $n}] [expr {$y + ($py - [winfo height $w] / 2.0) / $n}]
}

# Moves the tiles to where the view is. ALL 1 loads each missing tile now.
proc cards::Show {{all 0}} {
    variable w
    variable x
    variable y
    variable ax
    variable ay
    variable items
    variable frames
    if {$w eq "" || ![winfo exists $w] || [winfo width $w] < 2} return
    incr frames
    set f [Factor]
    set n [Size]
    set nx [expr {$x * $n - [winfo width $w] / 2.0 / $f}]
    set ny [expr {$y * $n - [winfo height $w] / 2.0 / $f}]
    # At rest between two points of the screen each picture would be blurred.
    if {$f == 1} { set nx [expr {round($nx)}]; set ny [expr {round($ny)}] }
    if {[$w cget -zoom] != $f} { $w configure -zoom $f }
    if {[dict size $items]} { $w move tile [expr {$ax - $nx}] [expr {$ay - $ny}] }
    set ax $nx
    set ay $ny
    Fill $all
    Tell
}

# The tiles that the window needs, the nearest to its middle first.
proc cards::Fill {{all 0}} {
    variable w
    variable ax
    variable ay
    variable level
    variable scheme
    variable items
    variable there
    variable timer
    set f [Factor]
    set x0 [expr {int(floor($ax / 256))}]
    set y0 [expr {int(floor($ay / 256))}]
    set x1 [expr {int(floor(($ax + [winfo width $w] / $f) / 256))}]
    set y1 [expr {int(floor(($ay + [winfo height $w] / $f) / 256))}]
    foreach key [dict keys $items] {
        scan $key %d_%d i j
        if {$i < $x0 - 1 || $i > $x1 + 1 || $j < $y0 - 1 || $j > $y1 + 1} { $w delete [dict get $items $key]; dict unset items $key }
    }
    set mx [expr {($x0 + $x1) / 2.0}]
    set my [expr {($y0 + $y1) / 2.0}]
    set want {}
    for {set j $y0} {$j <= $y1} {incr j} {
        for {set i $x0} {$i <= $x1} {incr i} {
            if {[dict exists $items ${i}_$j] || ![dict exists $there $scheme/$level/${i}_$j]} continue
            lappend want [list [expr {hypot($i - $mx, $j - $my)}] $i $j]
        }
    }
    after cancel $timer
    if {$want eq ""} return
    set want [lsort -real -index 0 $want]
    # Two in each frame keep the finger free.
    foreach t [expr {$all ? $want : [lrange $want 0 1]}] { Add {*}[lrange $t 1 2] }
    if {!$all && [llength $want] > 2} { set timer [after 8 cards::Fill] }
}

proc cards::Add {i j} {
    variable w
    variable ax
    variable ay
    variable level
    variable scheme
    variable items
    variable pictures
    variable home
    variable there
    variable loads
    set key $scheme/$level/${i}_$j
    if {[dict exists $pictures $key]} {
        set image [dict get $pictures $key]
        dict unset pictures $key
    } else {
        set image [image create photo -file $home/$key[dict get $there $key]]
        incr loads
    }
    dict set pictures $key $image
    dict set items ${i}_$j [$w create image [expr {$i * 256 - $ax}] [expr {$j * 256 - $ay}] -image $image -anchor nw -tags tile]
    $w lower tile
    if {[dict size $pictures] > 70} {
        foreach old [lrange [dict keys $pictures] 0 9] {
            if {[string match $scheme/$level/* $old] && [dict exists $items [file tail $old]]} continue
            image delete [dict get $pictures $old]
            dict unset pictures $old
        }
    }
}

# The tiles of another zoom, or of another scheme.
proc cards::Turn {to} {
    variable w
    variable level $to
    variable items
    if {$w eq "" || ![winfo exists $w]} return
    $w delete tile
    set items {}
    Show 1
}
proc cards::scheme {name} {
    variable scheme
    variable level
    set name [expr {$name eq "day" ? "day" : "night"}]
    if {$name eq $scheme} return
    set scheme $name
    variable w
    if {$w ne "" && [winfo exists $w]} { $w configure -background $::cards::empty($name) }
    Turn $level
}

proc cards::pan {dx dy} {
    variable x
    variable y
    variable z
    set n [expr {256.0 * 2.0 ** $z}]
    set x [expr {min(max($x - $dx / $n, 0.0), 1.0)}]
    set y [expr {min(max($y - $dy / $n, 0.0), 1.0)}]
    Show
}

proc cards::zoom {steps {at ""} {ease 1}} {
    variable w
    variable z
    variable zooms
    variable motion
    if {$at eq ""} { set at [list [expr {[winfo width $w] / 2.0}] [expr {[winfo height $w] / 2.0}]] }
    after cancel $motion
    variable goal
    # A button or a double tap goes one whole step from where the chart goes to.
    if {$ease && $steps == round($steps)} { set to [expr {$goal + $steps}] } else { set to [expr {$z + $steps}] }
    set to [expr {min(max($to, [lindex $zooms 0]), [lindex $zooms 1])}]
    if {$to == round($to)} { set to [expr {round($to)}]; set goal $to }
    if {$ease} { Ease $to $at [clock milliseconds] $z } else { To $to $at }
}
proc cards::Ease {to at start from} {
    variable motion
    set t [expr {min(1.0, ([clock milliseconds] - $start) / 200.0)}]
    To [expr {$t == 1 ? $to : $from + ($to - $from) * (1 - (1 - $t) ** 3)}] $at
    if {$t < 1} { set motion [after 8 [list cards::Ease $to $at $start $from]] }
}
# The place under AT stays there.
proc cards::To {to at} {
    variable w
    variable x
    variable y
    variable z
    variable level
    variable levels
    variable settle
    lassign $at px py
    set dx [expr {$px - [winfo width $w] / 2.0}]
    set dy [expr {$py - [winfo height $w] / 2.0}]
    set n0 [expr {256.0 * 2.0 ** $z}]
    set n1 [expr {256.0 * 2.0 ** $to}]
    set x [expr {$x + $dx / $n0 - $dx / $n1}]
    set y [expr {$y + $dy / $n0 - $dy / $n1}]
    set z $to
    set best [expr {min(max(round($z), [lindex $levels 0]), [lindex $levels 1])}]
    after cancel $settle
    set settle [after 160 [list cards::Settle $at]]
    if {$best != $level && abs($z - $level) > 0.85} { Turn $best; return }
    Show
}
# After a pinch the chart goes on to the next whole zoom, in the way of the
# fingers. A pinch of less than an eighth goes back.
proc cards::Settle {at} {
    variable z
    variable goal
    variable level
    variable settle
    if {[dict size $::chart::fingers]} { set settle [after 160 [list cards::Settle $at]]; return }
    if {$z == round($z)} { set goal [expr {round($z)}]; if {$level != $goal} { Turn $goal }; return }
    set goal [expr {int($z > $goal ? ceil($z - 0.125) : floor($z + 0.125))}]
    Ease $goal $at [clock milliseconds] $z
}

# A glide of the speed VX VY in points in a second, as the one of the core.
proc cards::fling {vx vy} {
    variable motion
    after cancel $motion
    if {$vx == 0 && $vy == 0} return
    Glide $vx $vy [clock milliseconds] 0 0
}
proc cards::Glide {vx vy start gx gy} {
    variable motion
    set t [expr {([clock milliseconds] - $start) / 1000.0}]
    set k [expr {0.32 * (1 - exp(-$t / 0.32))}]
    pan [expr {$vx * $k - $gx}] [expr {$vy * $k - $gy}]
    if {hypot($vx, $vy) * exp(-$t / 0.32) > 12} {
        set motion [after 8 [list cards::Glide $vx $vy $start [expr {$vx * $k}] [expr {$vy * $k}]]]
    }
}

proc cards::go {lon lat args} {
    variable x
    variable y
    variable z
    variable zooms
    variable motion
    after cancel $motion
    lassign [World $lon $lat] x y
    if {[dict exists $args -zoom]} { set z [expr {round(min(max([dict get $args -zoom], [lindex $zooms 0]), [lindex $zooms 1]))}] }
    To $z {0 0}
}

# 1 when the middle of the window is on a chart.
proc cards::covered {} {
    variable there
    variable scheme
    variable level
    variable x
    variable y
    set n [expr {1 << $level}]
    dict exists $there $scheme/$level/[expr {int($x * $n)}]_[expr {int($y * $n)}]
}

# The screens hear of a move at most 12 times in a second.
proc cards::Tell {} {
    variable told
    if {$told eq ""} { set told [after 80 { set cards::told ""; event generate . <<LookoutView>> }] }
}

proc cards::scale {} {
    variable y
    variable z
    set lat [lindex [Place 0 $y] 1]
    expr {40075016.686 * cos($lat * acos(-1) / 180) / (256 * 2.0 ** $z) / 0.00028}
}

proc cards::chart {verb args} {
    variable x
    variable y
    variable z
    variable levels
    switch $verb {
        pan { pan {*}$args }
        fling { fling {*}$args }
        zoom {
            set o [dict merge {-at {} -ease 1} [lrange $args 1 end]]
            zoom [lindex $args 0] [dict get $o -at] [dict get $o -ease]
        }
        go { go {*}$args }
        fit { go -76.4767 38.9763 -zoom 12 }
        view { return [list {*}[Place $x $y] $z 0] }
        scale { return [scale] }
        overscale { return [expr {max(1.0, 2.0 ** ($z - [lindex $levels 1]))}] }
        place { {*}[lindex $args end] ok [at [lindex $args 0] [lindex $args 1]] }
        state { return open }
        follow - courseup { if {$args eq ""} { return off } }
        building - withdrawn - remembered { return 0 }
        pin { dict set ::cards::pinned [lindex $args 0] [lrange $args 1 2] }
        unpin { dict unset ::cards::pinned [lindex $args 0] }
        pins { return [concat {*}[lmap {name place} $::cards::pinned { list $name [Point {*}$place] }]] }
        water { {*}[lindex $args end] ok [ask::water {*}[lrange $args 0 2]] }
    }
    return
}
