# Makes app/noaa/coast.tcl, the small map of the waters: the land and the large
# lakes of the United States in three parts, from the coastline of the app.
#
#   ztcl --allow file,channels --tclsh tools/coast.tcl ../vendor/gshhg/coastline.geojson.gz > app/noaa/coast.tcl
package require ztcl::json

# The name, the box WEST SOUTH EAST NORTH, and the width on the screen
set parts {states {-127.5 23.5 -65.5 50.5} 700 alaska {-179.5 50.5 -129.5 71.8} 150 hawaii {-161 18.3 -154.2 22.8} 150}
# Lakes smaller than this, in square degrees, are left out.
set small 0.7

set pi [expr {acos(-1)}]
proc y {lat} { expr {(1 - asinh(tan($lat * $::pi / 180)) / $::pi) / 2} }
# The least and the largest number of the values at I, 0 or 1, of POINTS
proc ends {points i} {
    set l [lsort -real [lmap p $points { lindex $p $i }]]
    return [list [lindex $l 0] [lindex $l end]]
}

# The part of a polygon on one side of a line.
proc clip {points axis limit less} {
    set out {}
    set q [lindex $points end]
    foreach p $points {
        set a [expr {([lindex $q $axis] <= $limit) == $less}]
        set b [expr {([lindex $p $axis] <= $limit) == $less}]
        if {$a != $b} {
            set t [expr {double($limit - [lindex $q $axis]) / ([lindex $p $axis] - [lindex $q $axis])}]
            lappend out [lmap v $q w $p { expr {$v + $t * ($w - $v)} }]
        }
        if {$b} { lappend out $p }
        set q $p
    }
    return $out
}

# Fewer points, with none of them farther than FAR from the old line.
proc thin {points far} {
    set last [expr {[llength $points] - 1}]
    set keep [list 0 $last]
    set todo [list [list 0 $last]]
    while {[llength $todo]} {
        lassign [lindex $todo end] a b
        set todo [lrange $todo 0 end-1]
        lassign [lindex $points $a] x0 y0
        lassign [lindex $points $b] x1 y1
        set dx [expr {$x1 - $x0}]
        set dy [expr {$y1 - $y0}]
        set n [expr {hypot($dx, $dy)}]
        set best $far
        set at 0
        for {set i [expr {$a + 1}]} {$i < $b} {incr i} {
            lassign [lindex $points $i] px py
            set d [expr {$n ? abs($dx * ($y0 - $py) - ($x0 - $px) * $dy) / $n : hypot($px - $x0, $py - $y0)}]
            if {$d > $best} { set best $d; set at $i }
        }
        if {$at} {
            lappend keep $at
            lappend todo [list $a $at] [list $at $b]
        }
    }
    return [lmap i [lsort -integer $keep] { lindex $points $i }]
}

set f [open [lindex $argv 0] rb]
set features [dict get [ztcl::json parse [encoding convertfrom utf-8 [zlib gunzip [read $f]]]] features]
close $f
puts {# The coast for the map of the waters. tools/coast.tcl makes this file: do not
# change it. The data is GSHHG (vendor/gshhg, LGPL).
#
# PART to {box {WEST SOUTH EAST NORTH} high HEIGHT land {{X Y ...} ...} lake ...}.
# X goes from 0 to 1000 over the width of the part, and Y has the same scale.
namespace eval noaa { variable coast }}
foreach {name box px} $parts {
    lassign $box w s e n
    set k [expr {1000 * 360 / ($e - $w)}]
    set top [y $n]
    set high [expr {([y $s] - $top) * $k}]
    set out {1 {} 2 {}}
    foreach f $features {
        set level [dict get $f properties level]
        if {$level ni {1 2}} continue
        set polygons [dict get $f geometry coordinates]
        if {[dict get $f geometry type] eq "Polygon"} { set polygons [list $polygons] }
        foreach p $polygons {
            set ring [lindex $p 0]
            lassign [ends $ring 0] west east
            lassign [ends $ring 1] south north
            if {$east < $w || $west > $e || $north < $s || $south > $n} continue
            if {$level == 2 && ($east - $west) * ($north - $south) < $small} continue
            set q [lmap a $ring { list [expr {([lindex $a 0] - $w) / 360 * $k}] [expr {([y [expr {max(-85, min(85, [lindex $a 1]))}]] - $top) * $k}] }]
            foreach {axis limit less} [list 0 -5 0 0 1005 1 1 -5 0 1 [expr {$high + 5}] 1] { set q [clip $q $axis $limit $less] }
            if {[llength $q] < 4} continue
            # Half a point of the screen is not to be seen.
            set q [thin $q [expr {500.0 / $px}]]
            if {[llength $q] < 4} continue
            lassign [ends $q 0] west east
            if {$east - $west > 1000.0 / $px} { dict lappend out $level [concat {*}[lmap a $q { lmap v $a { expr {round($v)} } }]] }
        }
    }
    puts "dict set noaa::coast $name \{"
    puts "    box {$box} high [format %.1f $high]"
    foreach {level word} {1 land 2 lake} {
        puts "    $word \{"
        foreach q [dict get $out $level] { puts "        {$q}" }
        puts "    \}"
    }
    puts "\}"
}
