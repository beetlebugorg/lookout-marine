# The places of a person, for chart.tcl with PANEL set: marks and routes
# (lookout-marine#58 and lookout-marine#55).
#   marks     the list of the marks           mark      one mark
#   markedit  its name, sign, and color       routes    the list of the routes
#   newroute  a route of points at the cross  route     a finger moves a point
#   active    the route that the boat follows
set PANEL $env(PANEL); set env(PANEL) ""
source [file join [file dirname [file normalize [info script]]] panels.tcl]

# No red and no green: those belong to the buoys and the lights of the chart.
array set M [expr {$pal eq "day"
    ? {blue #0b5cad teal #00686b orange #b45309 violet #6d3bbf brown #7a4a2b ink #14212b route #e38039 active #d63f24}
    : {blue #35648f teal #2c6a6b orange #94601f violet #66508f brown #7a5a40 ink #a9a08f route #301705 active #330803}}]
# The colors of S-52 for a route: APLRT, and PLRTE for the active one.
if {[info exists env(ROUTE)]} {lassign $env(ROUTE) M(route) M(active)}
foreach {sign d} {
    anchor "M12 7v14M12 3a2 2 0 1 0 0 4a2 2 0 0 0 0-4M8 10.500h8M4.500 14c.5 4 3.500 6.500 7.500 7c4-.5 7-3 7.500-7"
    fuel "M5 21v-16a2 2 0 0 1 2-2h5a2 2 0 0 1 2 2v16M3.500 21h12M5 10h9M14 12h2.500a1.500 1.500 0 0 1 1.500 1.500v3a1.500 1.500 0 0 0 3 0v-8l-3-3"
    food "M7 3v7M4.500 3v4.500a2.500 2.500 0 0 0 5 0v-4.500M7 10v11M17 21v-18c-3 1-4 4-4 9h4"
    care "M12 4l9.500 16.500h-19zM12 10v5M12 17.500v.2"
    flag "M6 21v-17.500M6 4.500h12l-3 4l3 4h-12"
    fish "M3 12c3-5 10-6 14-1.500l4-3v9l-4-3c-4 4.500-11 3.500-14-1.500M8 11v.2"
    star "M12 3.500l2.600 5.400l5.900.8l-4.300 4.100l1 5.900l-5.200-2.800l-5.200 2.800l1-5.900l-4.300-4.100l5.900-.8z"
    pen "M4 20l1-4l11-11l3 3l-11 11zM14 7l3 3" find "M10.5 4a6.5 6.5 0 1 0 0 13a6.5 6.5 0 0 0 0-13M15.3 15.3L20.5 20.5"
    undo "M8 5l-4 4l4 4M4 9h10a5.500 5.500 0 0 1 0 11h-5" bin "M4 6.500h16M9 6.500v-3h6v3M6.500 6.500l1 14h9l1-14M10 10.500v6M14 10.500v6"
    prev "M15 5l-7 7l7 7" way "M5 19a2 2 0 1 0 0 .1M19 5a2 2 0 1 0 0 .1M7 18l3-8l5 3l3-6"
} {
    image create icon s-$sign -data $d -size 22 -stroke 2 -viewbox {0 0 24 24}
}
ztk::style add "
.chipbox { border-radius: 20px; }
.dotbox { border-radius: 16px; }
.chipbox Label { color: [expr {$pal eq "day" ? "#ffffff" : "#05080a"}]; }
.field { background: transparent; border: 1px solid var(--soft); border-radius: 12px; }
.focus { background: transparent; border: 2px solid var(--go); border-radius: 12px; }
.ring { border: 3px solid var(--ink); border-radius: 26px; background: transparent; }
Label.sign { color: [expr {$pal eq "day" ? "#ffffff" : "#05080a"}]; }
Label.type { font-size: 17px; }
Label.hint { font-size: 14px; color: var(--soft); }
Label.warnt { font-size: 14px; font-weight: 600; color: [expr {$pal eq "day" ? "#8a4b00" : "#b98235"}]; }
"
proc chip {x y sign color {size 40}} {
    set f [new]; frame $f -background $::M($color); ztk::class $f add chipbox; ztk::style add "$f { background: $::M($color); }"
    label $f.i -image s-$sign; place $f.i -relx .5 -rely .5 -anchor center
    place $f -x $x -y $y -anchor center -width $size -height $size; return $f
}
proc field {x y w text {class field} {image ""}} {
    set f [new]; frame $f; ztk::class $f add $class
    label $f.l -text $text -image $image -compound left; ztk::class $f.l add [expr {$image eq "" ? "type" : "hint"}]
    place $f.l -x 14 -rely .5 -anchor w; place $f -x $x -y $y -width $w -height 46; return $f
}

# ---- on the chart
set mpp [expr {156543.03392 * cos(38.967 * acos(-1) / 180) / 2 ** $D(z)}]
proc far {x1 y1 x2 y2} {format "%.2f nm" [expr {hypot($x2-$x1, $y2-$y1) * $::mpp / 1852}]}
proc course {x1 y1 x2 y2} {return "[expr {round(atan2($x2-$x1, $y1-$y2) * 180 / acos(-1) + 360) % 360}]°"}
# A mark is a pin with a sign: the point of the pin is the place.
proc pin {x y sign color {name ""} {k 1}} {
    set c $::M($color); set r [expr {15 * $k}]; set cy [expr {$y - 29 * $k}]; set pts {}
    for {set a 150} {$a <= 390} {incr a 10} {lappend pts [expr {$x + $r * cos($a * acos(-1) / 180)}] [expr {$cy + $r * sin($a * acos(-1) / 180)}]}
    .c create polygon [concat $pts $x $y] -fill $c -outline $::K(halo) -width 5 -joinstyle round
    .c create polygon [concat $pts $x $y] -fill $c -outline $c -width 1 -joinstyle round
    # A label shows the sign: it is a widget over the canvas.
    set l .c.s[incr ::signs]; label $l -image s-$sign; ztk::class $l add sign
    ztk::style add "$l { background: $c; }"
    place $l -x $x -y $cy -anchor center
    if {$name ne ""} {words [expr {$x + $r + 6}] $cy $name w}
}
proc words {x y text anchor {color ""}} {
    if {$color eq ""} {set color $::K(boat)}
    foreach {i j} {-2 0 2 0 0 -2 0 2 -1.5 -1.5 1.5 1.5 -1.5 1.5 1.5 -1.5} {.c create text [expr {$x+$i}] [expr {$y+$j}] -text $text -anchor $anchor -font {Inter 13 bold} -fill $::K(halo)}
    .c create text $x $y -text $text -anchor $anchor -font {Inter 13 bold} -fill $color
}
proc leg {p q args} {
    .c create line {*}$p {*}$q -fill $::K(halo) -width 7 -capstyle round
    .c create line {*}$p {*}$q -fill $::M(route) -width 3.5 {*}$args
}
proc dot {x y n {picked 0}} {
    set r [expr {$picked ? 17 : 13}]
    .c create oval [expr {$x-$r-2}] [expr {$y-$r-2}] [expr {$x+$r+2}] [expr {$y+$r+2}] -fill $::K(halo) -outline {}
    .c create oval [expr {$x-$r}] [expr {$y-$r}] [expr {$x+$r}] [expr {$y+$r}] -width 3 -outline $::M(route) -fill [expr {$picked ? $::M(route) : $::K(halo)}]
    .c create text $x $y -text $n -font {Inter 13 bold} -fill [expr {$picked && $::pal eq "day" ? "#14212b" : $::K(boat)}]
}
# Between two points: a plus puts a new point there.
proc more {p q} {
    set x [expr {([lindex $p 0] + [lindex $q 0]) / 2}]; set y [expr {([lindex $p 1] + [lindex $q 1]) / 2}]
    .c create oval [expr {$x-10}] [expr {$y-10}] [expr {$x+10}] [expr {$y+10}] -fill $::K(halo) -outline $::M(route) -width 2
    .c create line [expr {$x-5}] $y [expr {$x+5}] $y -fill $::K(boat) -width 2; .c create line $x [expr {$y-5}] $x [expr {$y+5}] -fill $::K(boat) -width 2
}
set marks [list anchor blue "Good anchorage" [at {*}[expr {$small ? {62 -160} : {105 -215}}]] "Mud, 2.4 m. Open to the south" care orange "Shoal" [at -215 -148] "Keep north of it" fuel teal "Fuel dock" [at -300 -345] "Until 18:00. Channel 16" food violet "Crab house" [at -160 -455] "Dock for guests, 2 hours"]
set way [lmap o {{50 104} {-36 -81} {-135 -234} {-243 -352} {-330 -412}} {at {*}$o}]
proc pins {{names 0}} {foreach {s c n p t} $::marks {pin {*}$p $s $c [expr {$names ? $n : ""}]}}
proc length {} {set s 0; foreach p [lrange $::way 0 end-1] q [lrange $::way 1 end] {set s [expr {$s + hypot([lindex $q 0]-[lindex $p 0], [lindex $q 1]-[lindex $p 1])}]}; expr {$s * $::mpp / 1852}}
proc total {} {set n [length]; format "%d points, %.2f nm, %d min at 5.2 kn" [llength $::way] $n [expr {round($n / 5.2 * 60)}]}
proc tabs {names picked} {choice [expr {$::W-20}] 96 [expr {$::W-40}] $names $picked}
# A card above the numbers on a phone, and at the left on a wide screen
proc card {h title {w 400}} {
    global small m D H W by
    if {$small} {foreach g {.zoom .sc .follow} {place forget $g}; set W [expr {$D(w)-2*$m}]; open_ $m [expr {$D(h)-$D(low)-$H-12-$h}] $W $h $title} else {
        foreach g {.sc .pos .search} {place forget $g}
        set W $w; open_ $m $D(top) $W $h $title
    }
}
# A sheet in place of the numbers: the work on a route needs the room.
proc low {h title} {
    global small m D W
    if {!$small} {return [card $h $title 420]}
    foreach g {.zoom .sc .follow .bar .search} {place forget $g}
    set W [expr {$D(w)-2*$m}]; open_ $m [expr {$D(h)-$D(low)-$h}] $W $h $title
}

switch $PANEL {
    marks {
        pins 1; sheet Places 440; tabs {Marks Routes Tracks} Marks
        field 20 132 [expr {$W-40}] "Search 4 marks" field s-find
        text 20 192 head "Nearest first"; text [expr {$W-20}] 192 head "Sort" -anchor ne; set y 216
        set rows [lsort -real -index 0 [lmap {s c who p t} $marks {list [expr {hypot([lindex $p 0]-$D(bx), [lindex $p 1]-$D(by))}] $s $c $who $p $t}]]
        foreach r $rows {
            lassign $r - s c who p t; set h 68
            chip 40 [expr {$y+$h/2}] $s $c; name 74 $y $h $who $t
            text [expr {$W-20}] [expr {$y+$h/2-11}] row [far $D(bx) $D(by) {*}$p] -anchor e
            text [expr {$W-20}] [expr {$y+$h/2+11}] sub [course $D(bx) $D(by) {*}$p] -anchor e
            incr y $h; rule 74 $y [expr {$W-94}]
        }
        press 20 [expr {$y+16}] [expr {$W-40}] 50 main "Mark my place" s-flag
    }
    mark - markedit {
        lassign [lrange $marks 0 4] s c who p t
        pins; pin {*}$p $s $c "" 1.45
        if {$PANEL eq "mark"} {
            card 262 ""; chip 40 38 $s $c; text 72 38 title $who -anchor w
            text 20 66 type $t
            rule 20 100 [expr {$W-40}]
            fact 20 110 "From the boat" [far $D(bx) $D(by) {*}$p] ""; fact [expr {$W/2+10}] 110 "Course to it" [course $D(bx) $D(by) {*}$p] ""
            text 20 166 sub "38°58.54'N  76°27.46'W"
            press 20 196 [expr {($W-52)/2}] 50 press "Center" i-show; press [expr {32+($W-52)/2}] 196 [expr {($W-52)/2}] 50 press "Change" s-pen
        } else {
            low 452 "Change the mark"
            text 20 66 sub Name; field 20 86 [expr {$W-40}] $who focus
            text 20 142 sub Note; field 20 162 [expr {$W-40}] $t
            text 20 220 sub Sign; set k 0; set step [expr {($W-40.)/7}]
            foreach i {anchor fuel food care flag fish star} {
                set x [expr {20 + $step*($k+.5)}]
                if {$i eq $s} {set r [new]; frame $r; ztk::class $r add ring; place $r -x $x -y 262 -anchor center -width 46 -height 46}
                set l [new]; label $l -image s-$i; place $l -x $x -y 262 -anchor center; incr k
            }
            text 20 292 sub "Color"; set k 0; set step [expr {($W-40.)/6}]
            foreach i {blue teal orange violet brown ink} {
                set x [expr {20 + $step*($k+.5)}]
                if {$i eq $c} {set r [new]; frame $r; ztk::class $r add ring; place $r -x $x -y 334 -anchor center -width 48 -height 48}
                set f [new]; frame $f -background $M($i); ztk::class $f add dotbox; ztk::style add "$f { background: $M($i); }"; place $f -x $x -y 334 -anchor center -width 32 -height 32; incr k
            }
            press 20 382 [expr {($W-52)/2}] 50 press "Remove" s-bin; press [expr {32+($W-52)/2}] 382 [expr {($W-52)/2}] 50 main "Done"
        }
    }
    routes {
        foreach p [lrange $way 0 end-1] q [lrange $way 1 end] {leg $p $q}; set i 0; foreach p $way {dot {*}$p [incr i]}
        sheet Places 440; tabs {Marks Routes Tracks} Routes
        field 20 132 [expr {$W-40}] "Search 3 routes" field s-find
        text 20 192 head "Newest first"; text [expr {$W-20}] 192 head "Sort" -anchor ne; set y 216
        foreach {title t on} [list "Into Annapolis" "5 points, [format %.1f [length]] nm. Changed today" 1 "St. Michaels" "14 points, 24.6 nm. 12 December" 0 "Around the Bay Bridge" "8 points, 11.3 nm. 3 December" 0] {
            set h 68; name 20 $y $h $title $t
            if {$on} {text [expr {$W-52}] [expr {$y+$h/2}] sub "On chart" -anchor e}
            set l [new]; label $l -image i-next; place $l -x [expr {$W-30}] -y [expr {$y+$h/2}] -anchor center
            incr y $h; rule 20 $y [expr {$W-40}]
        }
        press 20 [expr {$y+16}] [expr {$W-40}] 50 main "New route" plus
        press 20 [expr {$y+76}] [expr {$W-40}] 50 press "Open a GPX file"
    }
    route {
        # The finger holds the handle below the point, so it does not hide it.
        foreach p [lrange $way 0 end-1] q [lrange $way 1 end] {leg $p $q; more $p $q}
        set i 0; foreach p $way {if {[incr i] != 3} {dot {*}$p $i}}
        lassign [lindex $way 2] x y
        if {$D(touch)} {
            set hy [expr {$y+78}]
            .c create line $x [expr {$y+20}] $x [expr {$hy-26}] -width 7 -fill $K(halo); .c create line $x [expr {$y+20}] $x [expr {$hy-26}] -width 3 -fill $K(boat)
            .c create oval [expr {$x-26}] [expr {$hy-26}] [expr {$x+26}] [expr {$hy+26}] -fill $K(halo) -outline $K(boat) -width 3
            foreach {a b c d} {-14 0 14 0 0 -14 0 14} {.c create line [expr {$x+$a}] [expr {$hy+$b}] [expr {$x+$c}] [expr {$hy+$d}] -arrow both -width 2.5 -fill $K(boat)}
        }
        dot $x $y 3 1
        low 290 "Into Annapolis"
        text 20 62 sub [total]
        text 20 84 warnt "Not checked against the depths."
        rule 20 110 [expr {$W-40}]
        press 12 120 48 48 rest "" s-prev; press [expr {$W-60}] 120 48 48 rest "" i-next
        text [expr {$W/2}] 124 row "Point 3" -anchor n
        text [expr {$W/2}] 148 sub "[far {*}[lindex $way 1] {*}[lindex $way 2]] at [course {*}[lindex $way 1] {*}[lindex $way 2]] from point 2" -anchor n
        set k [expr {($W-52)/2}]
        press 20 176 $k 46 press "Remove" s-bin; press [expr {32+$k}] 176 $k 46 press "Undo" s-undo
        press 20 230 [expr {$W-40}] 46 main "Done"
    }
    active {
        # S-52: a heavy dotted line, and the next point has a sign of its own.
        set M(route) $M(active)
        foreach p [lrange $way 0 end-1] q [lrange $way 1 end] {
            .c create line {*}$p {*}$q -fill $K(halo) -width 10 -capstyle round
            .c create line {*}$p {*}$q -fill $M(route) -width 7 -dash {1 11} -capstyle round
        }
        set i 0; foreach p $way {dot {*}$p [incr i]}
        lassign [lindex $way 1] x y; set r 20
        .c create oval [expr {$x-$r}] [expr {$y-$r}] [expr {$x+$r}] [expr {$y+$r}] -outline $K(halo) -width 7
        .c create oval [expr {$x-$r}] [expr {$y-$r}] [expr {$x+$r}] [expr {$y+$r}] -outline $M(route) -width 3.5
    }
    newroute {
        set way [lrange $way 0 2]
        foreach p [lrange $way 0 1] q [lrange $way 1 2] {leg $p $q}
        lassign [at -205 -335] x y; if {$small} {set x [expr {$D(w)/2 - 74}]; set y 145}
        leg [lindex $way end] [list $x $y] -dash {9 7}
        set i 0; foreach p $way {dot {*}$p [incr i]}
        foreach {w c} [list 6 $K(halo) 2.5 $K(cross)] {foreach {a b c1 d} {-26 0 -7 0 7 0 26 0 0 -26 0 -7 0 7 0 26} {.c create line [expr {$x+$a}] [expr {$y+$b}] [expr {$x+$c1}] [expr {$y+$d}] -width $w -fill $c -capstyle round}}
        set g [lindex $way end]
        .pos.t configure -text "[far {*}$g $x $y] at [course {*}$g $x $y]"
        low 248 "New route"
        place .pos -x [expr {$x + 34}] -y $y -anchor w -width 140 -height 34
        text 20 62 sub "Move the chart below the cross."
        text 20 84 warnt "Not checked against the depths."
        press 20 114 [expr {$W-40}] 54 main "Add point 4" plus
        set k [expr {($W-52)/2}]
        press 20 182 $k 46 press "Undo" s-undo; press [expr {32+$k}] 182 $k 46 press "Done"
    }
}
