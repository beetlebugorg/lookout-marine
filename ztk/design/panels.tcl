# The panels over the chart screen, for chart.tcl with PANEL set:
#   settings  the sections, on a phone only    depths  the page of the depths
#   charts    the charts and their sets        vessel  the card of a vessel
#   object    the report of an object of the chart
#   vessels   the list of all vessels              the first start: welcome, source, waters, terms, setup, ready
#   consent   before a plugin is installed         search  go to a place    marker  the card of one
#   display, text, vesselpage, alarms, connections, plugins, advanced      pages of the settings
# A big panel leaves the numbers of the boat free on a wide screen.
set touch $D(touch); set rowh [expr {$touch ? 60 : 50}]
array set C [expr {$pal eq "day" ? {shallow #61b7ff middle #a7d9fb deep #c9edff land #bfbe8f ink #14212b card #ffffff go #0b5cad bad #b3131b} : {shallow #071727 middle #03070a deep #000000 land #17160e ink #a9a08f card #0d1215 go #7a4a12 bad #c0262c}}]
ztk::style add "
.sheet { background: var(--card); border: 1px solid var(--edge); border-radius: 20px; box-shadow: 0 2px 14px var(--shade); }
Label.title { font-size: [expr {$small ? 20 : 20}]px; font-weight: 700; }
Label.row { font-size: [expr {$touch ? 17 : 15}]px; font-weight: 600; }
Label.sub { font-size: [expr {$touch ? 14 : 13}]px; color: var(--soft); }
Label.val { font-size: [expr {$touch ? 17 : 15}]px; color: var(--soft); }
Label.num { font-size: [expr {$touch ? 18 : 16}]px; font-weight: 700; }
Label.fact { font-size: [expr {$touch ? 21 : 19}]px; font-weight: 700; }
Label.head { font-size: [expr {$touch ? 14 : 13}]px; font-weight: 700; color: var(--soft); }
.press { border: 1px solid var(--line); border-radius: 14px; background: transparent; }
.main { border: 1px solid var(--go); border-radius: 14px; background: var(--go); }
.main Label { color: var(--goink); }
.ring { background: transparent; border: 3px solid var(--go); border-radius: 14px; }
.rest { background: transparent; border: 1px solid transparent; }
.picked { background: var(--line); border-radius: 12px; }
.off { background: transparent; border: 2px solid var(--soft); border-radius: 16px; }
.offknob { background: var(--soft); border-radius: 11px; }
.onsw { background: var(--go); border: 2px solid var(--go); border-radius: 16px; }
.onknob { background: var(--goink); border-radius: 11px; }
.grip { background: var(--soft); border-radius: 3px; }
Label.badtext { color: $C(bad); font-weight: 700; }
"
foreach {n d} {
    close "M6 6l12 12M18 6L6 18" back "M15 5l-7 7l7 7" next "M9 5l7 7l-7 7" check "M5 12.500l4.500 4.500L19 7.500"
    copy "M8 8h12v12h-12zM4 16v-12h12" show "M12 3v4M12 17v4M3 12h4M17 12h4M12 8a4 4 0 1 0 0 8a4 4 0 0 0 0-8"
    list "M4 7h16M4 12h16M4 17h16"
} {image create icon i-$n -data $d -size 22 -stroke 2 -viewbox {0 0 24 24}}  ;# a name such as "list" would hide the command
image create icon badsign -data "M8 2.500h8l5.500 5.500v8l-5.500 5.500h-8l-5.500-5.500v-8zM12 7v6M12 16.500v.2" -size 22 -stroke 2 -viewbox {0 0 24 24}

# ---- parts. Each one is placed in the panel P at X Y with the width W.
set n 0
proc new {} {return .p.x[incr ::n]}
proc text {x y class text args} {
    set w [new]; label $w -text $text; ztk::class $w add $class
    place $w -x $x -y $y {*}$args; return $w
}
proc rule {x y w} {set f [new]; frame $f -height 1; ztk::class $f add rule; place $f -x $x -y $y -width $w -height 1}
proc press {x y w h class text {image ""}} {
    set f [new]; frame $f; ztk::class $f add $class
    label $f.l -text $text -image $image -compound left; ztk::class $f.l add row
    place $f.l -relx .5 -rely .5 -anchor center; place $f -x $x -y $y -width $w -height $h
}
proc switch_ {x y on} {
    set f [new]; frame $f; ztk::class $f add [expr {$on ? "onsw" : "off"}]
    frame $f.k; ztk::class $f.k add [expr {$on ? "onknob" : "offknob"}]
    place $f.k -x [expr {$on ? 24 : 4}] -y 3 -width 22 -height 22; place $f -x $x -y $y -anchor e -width 54 -height 32
}
# A row with a name, a line below it, and room for a control at the right.
proc name {x y h title {sub ""}} {
    if {$sub eq ""} {text $x [expr {$y + $h/2}] row $title -anchor w} else {
        text $x [expr {$y + $h/2 - 11}] row $title -anchor w; text $x [expr {$y + $h/2 + 11}] sub $sub -anchor w
    }
}
# A number with minus and plus: no keyboard on a boat that moves.
proc stepper {x y value {room 62}} {
    set b [expr {$::touch ? 48 : 36}]; set w [expr {2*$b + $room}]
    set f [new]; frame $f; ztk::class $f add press
    label $f.m -image minus; label $f.p -image plus; label $f.v -text $value; ztk::class $f.v add num
    place $f.m -x [expr {$b/2}] -rely .5 -anchor center; place $f.p -x [expr {$w-$b/2}] -rely .5 -anchor center
    place $f.v -relx .5 -rely .5 -anchor center; place $f -x $x -y $y -anchor e -width $w -height $b
}
proc choice {x y w names picked} {
    set h [expr {$::touch ? 48 : 36}]; set f [new]; frame $f; ztk::class $f add press; set i 0; set k [expr {$w / [llength $names]}]
    foreach t $names {
        frame $f.$i; ztk::class $f.$i add [expr {$t eq $picked ? "main" : "rest"}]
        label $f.$i.l -text $t; ztk::class $f.$i.l add row; place $f.$i.l -relx .5 -rely .5 -anchor center
        place $f.$i -x [expr {$i*$k}] -y 0 -width $k -height $h; incr i
    }
    place $f -x $x -y $y -anchor e -width $w -height $h
}
proc fact {x y name value unit {class ""}} {
    text $x $y sub $name
    set v [text $x [expr {$y + 18}] fact $value]; if {$class ne ""} {ztk::class $v add $class}
    if {$unit ne ""} {label $v-u -text $unit; ztk::class $v-u add sub; place $v-u -in $v -relx 1 -x 3 -rely 1 -y -3 -anchor sw}
}
proc open_ {x y w h title {icon close}} {
    frame .p; ztk::class .p add sheet; place .p -x $x -y $y -width $w -height $h
    if {$::small} {set g [new]; frame $g; ztk::class $g add grip; place $g -relx .5 -y 8 -anchor n -width 40 -height 5}
    set b [new]; label $b -image i-close; place $b -x [expr {$w - 34}] -y 38 -anchor center
    if {$icon eq "back"} {set k [new]; label $k -image i-back; place $k -x 28 -y 38 -anchor center; text 48 38 title $title -anchor w} else {text 20 38 title $title -anchor w}
}
proc sheet {title {w 480} {icon close}} {
    global D m small
    foreach g {.zoom .sc .follow .pos .search .compass} {if {$small || $g in {.sc .pos .search}} {place forget $g}}
    if {$small} {
        place forget .bar; set ::W $D(w); open_ 0 96 $D(w) [expr {$D(h) - 76}] $title $icon
    } else {
        set ::W $w; open_ $m $D(top) $w [expr {$D(h) - $D(low) - $::H - 16 - $D(top)}] $title
    }
}
set sections [list Display [expr {$pal eq "day" ? "Day" : "Night"}] Depths "2 m" Text "" Charts "2 sets" Vessels "" Alarms "300 m" Connections "1 on" Plugins 5 Advanced ""]

proc preview {x y w h safe deep} {
    global C
    set c [new]; canvas $c -highlightthickness 0 -borderwidth 0 -background $C(deep) -width $w -height $h
    set a [expr {$w*.16}]; set b [expr {$w*.44}]; set d [expr {$w*.68}]
    $c create rectangle 0 0 $a $h -fill $C(land) -width 0 -outline {}
    $c create rectangle $a 0 $b $h -fill $C(shallow) -width 0 -outline {}
    $c create rectangle $b 0 $d $h -fill $C(middle) -width 0 -outline {}
    $c create line $b 0 $b $h -width 4 -fill $C(ink); $c create line $d 0 $d $h -width 1.5 -fill $C(ink)
    $c create text [expr {$b+9}] 16 -text $safe -anchor w -font {Inter 14 bold} -fill $C(ink)
    $c create text [expr {$d+7}] 16 -text $deep -anchor w -font {Inter 14} -fill $C(ink)
    foreach {px t} [list [expr {($a+$b)/2}] Shallow [expr {($b+$d)/2}] Safe [expr {($d+$w)/2}] Deep] {$c create text $px [expr {$h-18}] -text $t -font {Inter 14 bold} -fill $C(ink)}
    place $c -x $x -y $y -width $w -height $h
}
set icons [image names]
source [file join [file dirname [file normalize [info script]]] pages.tcl]

# The page of the depths, at X with the width W.
proc depths {x y w} {
    global C rowh touch
    set r [expr {$x + $w}]; set h [expr {$touch ? 92 : 84}]
    preview $x $y $w $h "3.6 m" "5.4 m"
    set y [expr {$y + $h + 8}]
    foreach {t s v} {
        "Safety line" "This chart draws it at 3.6 m" "2 m"
        "Shallow water" "Up to this depth" "2 m"
        "Deep water" "This chart draws it at 5.4 m" "5 m"
        "Bold depth numbers" "Up to this depth" "2 m"
    } {name $x $y $rowh $t $s; stepper $r [expr {$y+$rowh/2}] $v; incr y $rowh; rule $x $y $w}
    name $x $y $rowh "Depth numbers" "On the chart"; switch_ $r [expr {$y+$rowh/2}] 1; incr y $rowh; rule $x $y $w
    name $x $y $rowh "Unit"; choice $r [expr {$y+$rowh/2}] 176 {Meters Feet} Meters; incr y $rowh; rule $x $y $w
    name $x $y $rowh "Colors of the water"; choice $r [expr {$y+$rowh/2}] 176 {Two Four} Four; incr y $rowh
}

switch $env(PANEL) {
    settings {
        sheet Settings; set y 72
        foreach {t v} $sections {
            name 20 $y $rowh $t; set k [new]; label $k -image i-next; place $k -x [expr {$W-28}] -y [expr {$y+$rowh/2}] -anchor center
            text [expr {$W-48}] [expr {$y+$rowh/2}] val $v -anchor e
            incr y $rowh; if {$t ne "Advanced"} {rule 20 $y [expr {$W-40}]}
        }
    }
    depths - display - text - vesselpage - alarms - connections - plugins - advanced {
        set at [dict get {depths Depths display Display text Text vesselpage Vessels alarms Alarms connections Connections plugins Plugins advanced Advanced} $env(PANEL)]
        proc show {at x y w} {if {$at eq "Depths"} {depths $x $y $w} else {page $::pages($at) $x $y $w}}
        if {$small} {sheet $at 0 back; show $at 20 72 [expr {$W-40}]} else {
            sheet Settings [expr {$touch ? 640 : 620}]; set y 72; set lh [expr {$touch ? 58 : 48}]
            foreach {t v} $sections {
                if {$t eq $at} {set f [new]; frame $f; ztk::class $f add picked; place $f -x 12 -y $y -width 196 -height $lh}
                set l [text 26 [expr {$y+$lh/2}] row $t -anchor w]; if {$t eq $at} {raise $l; ztk::style add "$l { background: var(--line); }"}
                incr y $lh
            }
            set f [new]; frame $f; ztk::class $f add rule; place $f -x 220 -y 72 -width 1 -height [expr {$lh*9}]
            show $at 240 72 [expr {$W-260}]
        }
    }
    vessels {sheet Vessels; allVessels}
    waters - terms - ready {setup $env(PANEL)}
    consent {sheet "Install this plugin?"; consent}
    search {sheet "Go to"; goTo}
    welcome - source - setup {setup [dict get {welcome welcome source source setup depths} $env(PANEL)]}
    charts {
        sheet Charts; set r [expr {$W-20}]; set y 68
        text 20 $y head "Shown now"; incr y 24
        foreach {t s on} {"Lookout chart" "Drawn from your charts below" 1 "Open Waters Seamap" "Online, needs a connection" 0} {
            name 20 $y $rowh $t $s; if {$on} {set k [new]; label $k -image i-check; place $k -x [expr {$W-34}] -y [expr {$y+$rowh/2}] -anchor center}
            incr y $rowh; rule 20 $y [expr {$W-40}]
        }
        incr y 16; text 20 $y head "Your charts"; incr y 24
        name 20 $y $rowh "Annapolis Harbor" "1 chart, NOAA"; switch_ $r [expr {$y+$rowh/2}] 1; incr y $rowh; rule 20 $y [expr {$W-40}]
        name 20 $y $rowh "Chesapeake Bay" "42 charts, NOAA. 3 have a new edition"; switch_ $r [expr {$y+$rowh/2}] 1; incr y $rowh
        # The work goes on behind the chart, and says how long.
        set f [new]; frame $f; ztk::class $f add rule; place $f -x 20 -y [expr {$y+8}] -width [expr {$W-40}] -height 6
        set g [new]; frame $g -background $C(go); place $g -x 20 -y [expr {$y+8}] -width [expr {($W-40)*12/42}] -height 6
        text 20 [expr {$y+24}] sub "Getting ready: 12 of 42, about 3 minutes left"
        incr y 54
        set hb [expr {$touch ? 50 : 40}]; set wb [expr {($W-52)/2}]
        press 20 $y $wb $hb press "Stop"; press [expr {32+$wb}] $y $wb $hb press "Update 3"
        incr y [expr {$hb+10}]; rule 20 $y [expr {$W-40}]
        name 20 $y $rowh "1 file did not open" "bay-old.000 is cut off. Copy it again."
        set k [new]; label $k -image badsign; ztk::class $k add badtext; place $k -x [expr {$W-34}] -y [expr {$y+$rowh/2}] -anchor center
        incr y [expr {$rowh+8}]
        press 20 $y $wb $hb main "Get charts"; press [expr {32+$wb}] $y $wb $hb press "Add a file"
    }
    vessel - object - marker {
        if {$small} {foreach g {.zoom .sc .follow} {place forget $g}}
        lassign [expr {$env(PANEL) eq "vessel" ? [at -136 -232] : $env(PANEL) eq "marker" ? [at 40 -152] : [at -102 -238]}] ox oy
        if {$env(PANEL) eq "object"} {
            foreach {w c} [list 7 $K(halo) 3 $C(ink)] {.c create oval [expr {$ox-24}] [expr {$oy-28}] [expr {$ox+24}] [expr {$oy+20}] -width $w -outline $c}
        }
        set ph [expr {$small ? 288 : $touch ? 292 : 268}]; set W [expr {$small ? $D(w)-2*$m : 370}]
        if {$small} {set px $m; set py [expr {$D(h)-$D(low)-$H-12-$ph}]} else {set px [expr {round($ox)-46-$W}]; set py [expr {max($D(top)+100, round($oy)-120)}]}
        set hb [expr {$touch ? 50 : 40}]; set wb [expr {($W-52)/2}]; set yb [expr {$ph-$hb-16}]; set c2 [expr {20+($W-40)/3}]; set c3 [expr {20+($W-40)*2/3}]
        if {$env(PANEL) eq "marker"} {
            set ph [expr {$small ? 220 : 210}]; if {$small} {set py [expr {$D(h)-$D(low)-$H-12-$ph}]}; set yb [expr {$ph-$hb-16}]
            foreach {q u} [list $C(card) 9 $C(ink) 3] {.c create line $ox $oy $ox [expr {$oy-34}] -width $u -fill $q -capstyle round}
            .c create polygon $ox [expr {$oy-36}] [expr {$ox+26}] [expr {$oy-27}] $ox [expr {$oy-18}] -fill $C(ink) -outline $C(card) -width 2
            foreach {i j c} [list -1.5 0 $C(card) 1.5 0 $C(card) 0 -1.5 $C(card) 0 1.5 $C(card) 0 0 $C(ink)] {
                .c create text [expr {$ox+32+$i}] [expr {$oy-26+$j}] -text "Crab pots" -anchor w -font {Inter 13 bold} -fill $c
            }
            open_ $px $py $W $ph "Crab pots"; text 20 56 sub "Your marker, since Sunday"
            fact 20 84 "Distance" 0.18 nm; fact $c2 84 "Direction" 015° ""
            press 20 $yb $wb $hb press "Rename"; press [expr {32+$wb}] $yb $wb $hb press "Remove"
        } elseif {$env(PANEL) eq "vessel"} {
            open_ $px $py $W $ph "Thunder Bay"; text 20 56 sub "Motor yacht, 14 m. Heard 4 seconds ago"
            set b [expr {$alarm ? "badtext" : ""}]
            fact 20 88 "Closest" 120 m $b; fact $c2 88 "In" 2 min $b
            if {$alarm} {set k [new]; label $k -image alarm; ztk::class $k add badtext; place $k -x [expr {$c3+10}] -y 90}
            rule 20 142 [expr {$W-40}]
            fact 20 154 "Distance" 0.31 nm; fact $c2 154 "Speed" 4.0 kn; fact $c3 154 "Course" 180° ""
            press 20 $yb $wb $hb press "All vessels" i-list; press [expr {32+$wb}] $yb $wb $hb press "Center" i-show
        } else {
            open_ $px $py $W $ph "Lighted Buoy 5"; text 20 56 sub "Annapolis Harbor Channel, port side"
            fact 20 86 "Light" "Green, flashes each 4 s" ""
            text 20 134 sub "Fl G 4s on the chart. Green pillar buoy."
            rule 20 160 [expr {$W-40}]
            text 20 168 sub "Seasonal: a nun buoy replaces it in ice."
            text 20 190 sub "38°58.30'N  76°27.72'W, 0.30 nm at 337°"
            press 20 $yb $wb $hb press "2 more here" i-list; press [expr {32+$wb}] $yb $wb $hb press "Copy" i-copy
        }
    }
}

# A text must not lie on a control or on another text, and must end in the panel.
update; update
# An image is a command, so a proc with the same name takes the picture away.
foreach i $icons {if {$i ni [image names]} {puts stderr "the icon $i is gone: a proc has its name"; exit 1}}
set seen {}
foreach w [winfo children .p] {
    if {[winfo ismapped $w] && ([winfo class $w] eq "Label" || [llength [winfo children $w]])} {
        lappend seen $w [winfo x $w] [winfo y $w] [expr {[winfo x $w]+[winfo width $w]}] [expr {[winfo y $w]+[winfo height $w]}]
    }
}
proc what {w} {expr {[winfo class $w] eq "Label" ? "\"[$w cget -text]\"[$w cget -image]" : "a control"}}
foreach {w x y r b} $seen {
    if {[winfo class $w] ne "Label" || [$w cget -text] eq ""} continue
    if {$r > [winfo width .p]-8} {puts stderr "$env(OUT): [what $w] goes out of the panel"; exit 1}
    foreach {v x2 y2 r2 b2} $seen {
        if {$v eq $w || ([winfo class $v] ne "Label" && $x >= $x2 && $r <= $r2 && $y >= $y2 && $b <= $b2)} continue
        if {$x < $r2-1 && $x2 < $r-1 && $y+4 < $b2-3 && $y2+3 < $b-4} {puts stderr "$env(OUT): [what $w] lies on [what $v]"; exit 1}
    }
}
