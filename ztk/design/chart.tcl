# The chart screen of Lookout Marine as a design, from widgets of ztk.
#   DEVICE narrow|phone|moved|tablet|computer   PALETTE day|night   ALARM 0|1   OUT file.png
#   PANEL settings|depths|charts|vessel|object, or nothing: see panels.tcl
#         marks|mark|markedit|routes|route|newroute|active: see places.tcl
#   OLD 0|1|2: the depth is new, 3 minutes old, or too old to show
set dev $env(DEVICE); set pal $env(PALETTE); set alarm $env(ALARM); set old [expr {[info exists env(OLD)] ? $env(OLD) : 0}]; set here $env(HERE)
array set D [dict get {
    narrow   {w 360 h 780 z 15.35 bx 262 by 372 top 54 low 20 m 12 b 56 touch 1}
    phone    {w 390 h 844 z 15.35 bx 235 by 470 top 54 low 20 m 12 b 56 touch 1}
    moved    {w 390 h 844 z 15.0 bx 290 by 560 top 54 low 20 m 12 b 56 touch 1}
    tablet   {w 1180 h 820 z 15.7 bx 740 by 520 top 28 low 16 m 16 b 60 touch 1}
    computer {w 1440 h 868 z 15.95 bx 900 by 560 top 16 low 16 m 16 b 44 touch 0}
} $dev]
wm geometry . $D(w)x$D(h)
set small [expr {$D(w) < 500}]
if {$pal eq "day"} {
    set V {--card: #ffffff; --ink: #14212b; --soft: #52616c; --line: #d9e0e5; --go: #0b5cad; --goink: #ffffff; --bad: #b3131b; --badink: #ffffff; --edge: #ffffff; --shade: rgba(10,25,40,0.28)}
    array set K {boat #14212b halo #ffffff track #0b5cad ais #b012a8 bad #d0101a cross #14212b}
} else {
    set V {--card: #0d1215; --ink: #a9a08f; --soft: #756f64; --line: #252b2f; --go: #7a4a12; --goink: #e0c9a6; --bad: #7a1216; --badink: #f0c4bc; --edge: #333a3e; --shade: rgba(0,0,0,0.6)}
    array set K {boat #a9a08f halo #05080a track #2f5f8c ais #8a2f85 bad #c0262c cross #a9a08f}
}
ztk::style add ":root { $V }
* { layout-animation: none; width-hold: none; }
.card, .round { border: 1px solid var(--edge); }
.card { background: var(--card); border-radius: 20px; box-shadow: 0 2px 10px var(--shade); }
.round { background: var(--card); border-radius: 30px; box-shadow: 0 2px 10px var(--shade); }
.on { border: 1px solid var(--go); background: var(--go); color: var(--goink); }
.alarm { background: var(--bad); border-radius: 18px; box-shadow: 0 2px 12px var(--shade); }
Label { background: transparent; color: var(--ink); padding: 0; }
Label.name { font-size: [expr {$D(touch) ? 13 : 12}]px; color: var(--soft); font-weight: 600; }
Label.big { font-size: [expr {$small ? 34 : $D(touch) ? 38 : 30}]px; font-weight: 700; }
Label.age { font-size: [expr {$D(touch) ? 13 : 12}]px; color: var(--ink); font-weight: 700; }
Label.old { font-weight: 400; color: var(--soft); }
Label.unit { font-size: 15px; color: var(--soft); font-weight: 600; }
Label.chip { font-size: [expr {$D(touch) ? 14 : 13}]px; font-weight: 600; }
Label.nav { font-size: [expr {$D(touch) ? 13 : 12}]px; font-weight: 600; }
Label.onink { color: var(--goink); font-weight: 700; font-size: 16px; }
Label.a1 { color: var(--badink); font-weight: 700; font-size: 18px; }
Label.a2 { color: var(--badink); font-size: 15px; }
Label.abtn { color: var(--badink); font-weight: 700; font-size: 16px; border: 2px solid var(--badink); border-radius: 14px; }
"
foreach {n d} {
    search "M10.5 4a6.5 6.5 0 1 0 0 13a6.5 6.5 0 0 0 0-13M15.3 15.3L20.5 20.5"
    plus "M12 5v14M5 12h14" minus "M5 12h14"
    charts "M3 6l6-2.5l6 2.5l6-2.5v14.5l-6 2.5l-6-2.5l-6 2.5zM9 3.5v14.5M15 6v14.5"
    places "M12 3a6.500 6.500 0 0 1 6.500 6.500c0 4.500-6.500 11.500-6.500 11.500s-6.500-7-6.500-11.500a6.500 6.500 0 0 1 6.500-6.500M12 7.500a2 2 0 1 0 0 4a2 2 0 0 0 0-4"
    vessels "M4 14h16l-2.5 6h-11zM7 14v-4h8l2 4M10 10v-5"
    night "M20 14.5a8.5 8.5 0 1 1-10.5-10.5a7 7 0 0 0 10.5 10.5z"
    day "M12 8a4 4 0 1 0 0 8a4 4 0 0 0 0-8M12 2v2.5M12 19.5v2.5M2 12h2.5M19.500 12h2.5M5 5l1.700 1.700M17.300 17.300l1.700 1.700M5 19l1.700-1.700M17.300 6.700l1.700-1.700"
    settings "M4 7h9M17 7h3M4 17h3M11 17h9M15 5a2 2 0 1 0 0 4a2 2 0 0 0 0-4M9 15a2 2 0 1 0 0 4a2 2 0 0 0 0-4"
    boat "M12 2.500c3.500 4 4.500 8 4.500 12v6.500h-9v-6.500c0-4 1-8 4.500-12z"
    north "M12 3l5 16l-5-3.500l-5 3.500z"
} {image create icon $n -data $d -size [expr {$D(touch) ? 26 : 22}] -stroke 2 -viewbox {0 0 24 24}}

image create icon clock -data "M12 3a9 9 0 1 0 0 18a9 9 0 0 0 0-18M12 7v5l3.500 2" -size 14 -stroke 2.5 -viewbox {0 0 24 24}
image create icon alarm -data "M8 2.500h8l5.500 5.500v8l-5.500 5.500h-8l-5.500-5.500v-8zM12 7v6M12 16.500v.2" -size 40 -stroke 2 -viewbox {0 0 24 24}

# ---- the chart, the boat, and the traffic
canvas .c -highlightthickness 0 -borderwidth 0 -width $D(w) -height $D(h)
place .c -x 0 -y 0 -relwidth 1 -relheight 1
image create photo chart -file $here/c/$dev-$pal.png -density 2
.c create image 0 0 -image chart -anchor nw
set F [expr {2 ** ($D(z) - 15.8)}]
proc at {dx dy} {list [expr {$::D(bx) + $dx * $::F}] [expr {$::D(by) + $dy * $::F}]}
proc turn {x y deg pts {k 1}} {
    set a [expr {$deg * acos(-1) / 180}]; set out {}
    foreach {px py} $pts {lappend out [expr {$x + $k * ($px * cos($a) - $py * sin($a))}] [expr {$y + $k * ($px * sin($a) + $py * cos($a))}]}
    return $out
}
proc line {pts args} {
    .c create line $pts -fill $::K(halo) -width 6 -capstyle round -joinstyle round
    .c create line $pts -width 3 -capstyle round -joinstyle round {*}$args
}
line [concat {*}[lmap {x y} {260 170 190 150 120 112 60 68 24 32 0 0} {at $x $y}]] -fill $K(track) -smooth 1
# A vessel in alarm has an octagon around it, the same shape as in the banner.
proc ship {x y deg color v name {side w} {danger 0}} {
    set p [turn $x $y $deg [list 0 -16 0 [expr {-16 - $v}]]]
    .c create line $p -fill $color -width 2.5 -dash {7 5}
    if {$danger} {
        set o [turn $x $y 0 {-12 -29 12 -29 29 -12 29 12 12 29 -12 29 -29 12 -29 -12}]
        .c create polygon $o -fill {} -outline $::K(halo) -width 8
        .c create polygon $o -fill {} -outline $color -width 4
    }
    set t [turn $x $y $deg {0 -16 9 12 -9 12}]
    .c create polygon $t -fill $::K(halo) -outline $color -width 3
    if {$name ne ""} {
        set tx [expr {$side eq "w" ? $x + ($danger ? 40 : 18) : $x - ($danger ? 40 : 18)}]
        foreach {i j} {-1.5 0 1.5 0 0 -1.5 0 1.5} {.c create text [expr {$tx+$i}] [expr {$y+$j}] -text $name -anchor $side -font {Inter 13 bold} -fill $::K(halo)}
        .c create text $tx $y -text $name -anchor $side -font {Inter 13 bold} -fill $color
    }
}
ship {*}[at -136 -232] 180 [expr {$alarm ? $K(bad) : $K(ais)}] [expr {$small ? 60 : 86}] [expr {$dev eq "moved" ? "" : "Thunder Bay"}] [expr {$small ? "w" : "e"}] $alarm
ship {*}[at 150 -90] 262 $K(ais) 40 [expr {$small ? "" : "Osprey"}] w
ship {*}[at -300 -330] 20 $K(ais) 0 [expr {$small ? "" : "Harbor Queen"}] e
if {!$small} {ship {*}[at 330 60] 205 $K(ais) 62 "Bay Runner" w}
set x $D(bx); set y $D(by)
set tip [turn $x $y -33 [expr {$small ? {0 -20 0 -100} : {0 -20 0 -128}}]]
line $tip -fill $K(boat)
lassign [lrange $tip 2 3] tx ty
.c create oval [expr {$tx-7}] [expr {$ty-7}] [expr {$tx+7}] [expr {$ty+7}] -outline $K(boat) -width 3 -fill $K(halo)
.c create polygon [turn $x $y -36 {0 -26 7 -14 10 0 9 20 -9 20 -10 0 -7 -14}] -fill $K(boat) -outline $K(halo) -width 3 -joinstyle round

# ---- parts
proc round {w image args} {
    frame $w -width $::D(b) -height $::D(b); ztk::class $w add round
    label $w.i -image $image; place $w.i -relx .5 -rely .5 -anchor center
}
set b $D(b); set m $D(m); set R [expr {$D(w) - $m}]
round .search search
frame .compass -width $b -height $b; ztk::class .compass add round
label .compass.i -image north; label .compass.n -text N; ztk::class .compass.n add chip
place .compass.i -relx .5 -rely .36 -anchor center; place .compass.n -relx .5 -rely .76 -anchor center
frame .zoom -width $b -height [expr {2 * $b}]; ztk::class .zoom add round
label .zoom.p -image plus; label .zoom.m -image minus; frame .zoom.l -height 1; ztk::style add {.rule { background: var(--line); }}
ztk::class .zoom.l add rule
place .zoom.p -relx .5 -rely .25 -anchor center; place .zoom.m -relx .5 -rely .75 -anchor center
place .zoom.l -relx .2 -rely .5 -relwidth .6 -height 1

# An old value: the clock with its age, thin digits, and a dashed line
# below them.
# None of the three needs a color.
proc value {w name v unit {age ""}} {
    frame $w -background {}; ztk::style add "$w { background: transparent; }"
    label $w.n -text $name; ztk::class $w.n add name
    label $w.v -text $v; ztk::class $w.v add big
    label $w.u -text $unit; ztk::class $w.u add unit
    if {$age ne ""} {
        ztk::class $w.v add old
        label $w.a -image clock -text $age -compound left; ztk::class $w.a add age
        place $w.a -in $w.n -relx 1 -x 8 -rely .5 -anchor w
        grid columnconfigure $w 2 -minsize 60
        canvas $w.d -height 2 -width 200 -highlightthickness 0 -borderwidth 0 -background [expr {$::pal eq "day" ? "#ffffff" : "#0d1215"}]
        $w.d create line 0 1 200 1 -width 2 -dash {6 4} -fill [expr {$::pal eq "day" ? "#14212b" : "#a9a08f"}]
        if {[string is double $v]} {place $w.d -in $w.v -relx 0 -rely 1 -y -2 -relwidth 1 -height 2}
    }
    grid $w.n -columnspan 3 -sticky w; grid $w.v $w.u -sticky sw
    grid configure $w.u -pady [list 0 [expr {$::small ? 6 : 7}]] -padx {3 0}
}
frame .bar; ztk::class .bar add card
value .bar.speed Speed 5.2 kn; value .bar.course Course 327° {}; value .bar.depth Depth {*}[lindex {{5.4 m} {5.4 m "3 min"} {"– –" m "12 min"}} $old]
set places [expr {[info exists env(PANEL)] && $env(PANEL) in {marks mark markedit routes route newroute active}}]
set navs [list charts Charts {*}[expr {$places ? {places Places} : {}}] vessels Vessels [expr {$pal eq "day" ? "night" : "day"}] [expr {$pal eq "day" ? "Night" : "Day"}] settings Settings]
foreach {i t} $navs {
    label .bar.$i -image $i -text $t -compound top; ztk::class .bar.$i add nav
}
# The scale: a bar of a round distance, with the number that opens the entry
set meters 200; set px [expr {$meters / (156543.03392 * cos(38.967 * acos(-1) / 180) / 2 ** $D(z))}]
frame .sc; ztk::class .sc add card; ztk::style add {.sc { border-radius: 14px; } .tick { background: var(--ink); }}
label .sc.t -text "$meters m"; ztk::class .sc.t add chip
label .sc.s -text "1:[regsub {(\d)(\d{3})$} [expr {round($meters / $px / 0.0002645833 / 100) * 100}] {\1,\2}]"; ztk::class .sc.s add chip
frame .sc.b -height 3 -width [expr {round($px)}]; ztk::class .sc.b add tick
foreach e {l r} {frame .sc.$e -width 3 -height 9; ztk::class .sc.$e add tick}

if {$small} {
    set H 178; place .bar -x $m -y [expr {$D(h) - $D(low) - $H}] -width [expr {$D(w) - 2*$m}] -height $H
    foreach {p x} [list speed 20 course [expr {$D(w) - 252}] depth [expr {$D(w) - 134}]] {place .bar.$p -x $x -y 14}
    frame .bar.l -height 1; ztk::class .bar.l add rule; place .bar.l -x 16 -y 98 -relwidth 1 -width -32 -height 1
    set n 0; foreach {i t} $navs {place .bar.$i -relx [expr {($n + .5) / ([llength $navs] / 2)}] -y 137 -anchor center; incr n}
    set by [expr {$D(h) - $D(low) - $H - 12}]
} else {
    set H [expr {$D(touch) ? 96 : 80}]; set W [expr {$D(touch) ? 900 : 860}]
    place .bar -x [expr {$D(w)/2}] -y [expr {$D(h) - $D(low)}] -anchor s -width $W -height $H
    foreach {p x} {speed 28 course 178 depth 322} {place .bar.$p -x $x -rely .5 -anchor w}
    frame .bar.l -width 1; ztk::class .bar.l add rule; place .bar.l -x 460 -rely .2 -relheight .6 -width 1
    set n 0; foreach {i t} $navs {place .bar.$i -x [expr {516 + $n * ($W - 576) / ([llength $navs] / 2 - 1)}] -rely .5 -anchor center; incr n}
    set by [expr {$D(h) - $D(low)}]
}
place .search -x $m -y $D(top); place .compass -x $R -y $D(top) -anchor ne
place .zoom -x $R -y $by -anchor se
# The boat: filled while the chart follows it. When the chart was moved, it says what a press does.
if {$dev eq "moved"} {
    frame .follow -width 176 -height $b; ztk::class .follow add round; ztk::class .follow add on
    label .follow.i -image boat -text "Back to boat" -compound left; ztk::class .follow.i add onink; ztk::style add {.follow.i { padding: 0 4px; }}
    place .follow.i -relx .5 -rely .5 -anchor center
    place .follow -x $m -y $by -anchor sw
} else {
    round .follow boat; ztk::class .follow add on; ztk::class .follow.i add onink
    place .follow -x $R -y [expr {$by - 2*$b - 12}] -anchor se
}
set sw [expr {round($px) + 96}]; set sh 44
if {$dev eq "moved"} {place .sc -x $m -y [expr {$by - $b - 12}] -anchor sw -width $sw -height $sh} else {place .sc -x $m -y [expr {$small ? $by : $by - ($dev eq {tablet} ? $H + 12 : 0)}] -anchor sw -width $sw -height $sh}
place .sc.b -x 14 -y 31; place .sc.l -x 14 -y 25; place .sc.r -x [expr {14 + round($px) - 3}] -y 25
place .sc.t -x 14 -y 6; place .sc.s -x [expr {$sw - 14}] -y 6 -anchor ne
label .sc.k -text Harbor; ztk::class .sc.k add name; place .sc.k -x [expr {$sw - 14}] -y 24 -anchor ne
# Closer than the survey: the scale of the chart is in CSCL
set over [expr {$env(CSCL) / ($meters / $px / 0.0002645833)}]
if {$over > 1.05} {
    label .sc.o -text [format "Zoomed in ×%.1f past the survey" $over]; ztk::class .sc.o add warn
    ztk::style add "Label.warn { font-size: 13px; font-weight: 600; color: [expr {$pal eq {day} ? {#8a4b00} : {#b98235}}]; }"
    place .sc -height 68 -width [set sw [expr {max($sw, 234)}]]; foreach w {.sc.s .sc.k} {place $w -x [expr {$sw - 14}]}
    place .sc.o -x 14 -y 44
}

# The place that the numbers are about: the cross on a touch screen, the pointer on a computer
frame .pos; ztk::class .pos add card; ztk::style add {.pos { border-radius: 14px; }}
label .pos.t; ztk::class .pos.t add chip; place .pos.t -relx .5 -rely .5 -anchor center
if {$dev eq "moved"} {
    set cx [expr {$D(w)/2}]; set cy 330
    foreach {w c} [list 6 $K(halo) 2.5 $K(cross)] {
        foreach {x1 y1 x2 y2} {-26 0 -7 0 7 0 26 0 0 -26 0 -7 0 7 0 26} {.c create line [expr {$cx+$x1}] [expr {$cy+$y1}] [expr {$cx+$x2}] [expr {$cy+$y2}] -width $w -fill $c -capstyle round}
    }
    .pos.t configure -text "38°58.21'N  76°27.98'W\n[format "%.2f nm" [expr {hypot($cx-$D(bx),$cy-$D(by)) * $meters / $px / 1852}]] from the boat, [expr {round(atan2($cx-$D(bx),$D(by)-$cy) * 180 / acos(-1)) % 360}]°" -justify center
    place .pos -x $cx -y [expr {$cy + 40}] -anchor n -width 214 -height 52
} elseif {$dev eq "computer"} {
    .pos.t configure -text "38°58.36'N  76°28.11'W"
    place .pos -x $m -y [expr {$by - 80}] -anchor sw -width 190 -height 36
}
if {$alarm} {
    set aw [expr {$small ? $D(w) - 2*$m : 620}]; set ah [expr {$small ? 132 : 84}]
    frame .alarm; ztk::class .alarm add alarm
    label .alarm.a -text "Thunder Bay passes very close"; ztk::class .alarm.a add a1
    label .alarm.i -image alarm; ztk::class .alarm.i add a1; place .alarm.i -x 16 -y [expr {$small ? 18 : 22}]
    label .alarm.b -text "120 m from you, in 2 minutes"; ztk::class .alarm.b add a2
    label .alarm.s -text "Show"; label .alarm.k -text "OK"; ztk::class .alarm.s add abtn; ztk::class .alarm.k add abtn
    place .alarm.a -x 68 -y 16; place .alarm.b -x 68 -y 42
    if {$small} {
        place .alarm.s -x 16 -y 74 -width [expr {($aw - 44)/2}] -height 46; place .alarm.k -x [expr {28 + ($aw-44)/2}] -y 74 -width [expr {($aw - 44)/2}] -height 46
        place .alarm -x $m -y $D(top) -width $aw -height $ah
        place .search -y [expr {$D(top) + $ah + 10}]; place .compass -y [expr {$D(top) + $ah + 10}]
    } else {
        place .alarm.s -x [expr {$aw - 224}] -rely .5 -anchor w -width 100 -height 52; place .alarm.k -x [expr {$aw - 116}] -rely .5 -anchor w -width 100 -height 52
        place .alarm -x [expr {$D(w)/2}] -y $D(top) -anchor n -width $aw -height $ah
    }
}
if {$small} {.c create text 34 28 -text 9:41 -anchor w -font {Inter 16 bold} -fill $K(boat)}
if {[info exists env(PANEL)] && $env(PANEL) ne ""} {source [file join [file dirname [file normalize [info script]]] [expr {$places ? "places.tcl" : "panels.tcl"}]]}
update; update
set f [open $env(OUT) wb]; puts -nonewline $f [binary decode base64 [ztk::snapshot .]]; close $f
exit
