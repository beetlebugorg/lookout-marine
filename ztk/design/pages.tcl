# The other pages of the settings, the list of all vessels, and the first
# start, for panels.tcl. A page is a list of rows:
#   head TEXT | on NAME SUB 0|1 | step NAME SUB VALUE | pick NAME {CHOICES} CHOSEN
#   to NAME SUB VALUE | say TEXT | button TEXT | state NAME SUB WORD GOOD
set pages(Display) {
    head "Colors" schemes {} head "How much the chart shows" wide {Base Standard All} Standard say "All has the most. Base has only what you need to stay safe."
    head "Symbols" on "Simple symbols" "Easy to see from far away" 1 on "Full lines of the lights" "To the end of their range" 0 on "Symbols on boundaries" "Not only a line" 1
}
set pages(Text) {
    head "On the chart" on "Names of places" "" 0 on "Lights" "Such as Fl G 4s" 1 on "Other text" "" 0
    head "Size" step "All symbols, text" "" "100 %" step "Text" "" "100 %" step "Depth numbers" "" "80 %"
}
set pages(Vessels) {
    to "All vessels" "4 near you" "" head "Other vessels" step "Line ahead" "Its place by then" "6 min" step "Hide slow vessels" "At 0, all show" "0 kn"
    head "Your boat" step "Line ahead" "Your place by then" "6 min"
}
set pages(Alarms) {
    on "Collision alarm" "Sound, banner, and octagon" 1 step "Closer than" "When it passes you" "300 m" step "Sooner than" "From now" "5 min"
    button "Try the sound" say "The sound comes again each 10 seconds, until you press OK or the vessel is clear."
}
set pages(Connections) {
    head "Your instruments" state "Boat network" "NMEA 0183, 192.168.1.20, port 10110" "Data comes" 1 state "Old plotter" "NMEA 0183, 192.168.1.44, port 10110" "No answer for 5 min" 0
    head "Found on this network" state "Signal K server" "openplotter, port 8375" "Press to add" 2 button "Add by address"
}
set pages(Plugins) {
    state "Vessels (AIS)" "Came with the app" "Runs" 1 state "NMEA 0183" "Came with the app" "Runs" 1 state "Signal K" "Came with the app" "Off" 2 state "Your boat" "Came with the app" "Runs" 1
    state "Laylines" "Came with the app" "Stopped: no wind data" 0 button "Install from a file" say "Before a plugin is installed, you see what it may do."
}
set pages(Advanced) {
    head "Warnings of the chart" on "Zoomed in too far" "" 1 on "Dangers in shallow water" "" 1 on "Quality of the survey" "" 0 on "Signs for more information" "" 0
    head "Dates" on "Seasonal objects" "Only when they are there" 1 on "Mark seasonal objects" "" 0 to "Date of the chart" "" "Today"
    head "About" to "Version" "" "0.3.0" to "Licenses" "" ""
}

proc page {rows x y w} {
    global rowh touch small C pal
    set r [expr {$x+$w}]; set mid [expr {$rowh/2}]; set i 0
    while {$i < [llength $rows]} {
        switch [lindex $rows $i] {
            head {if {$i} {incr y 14}; text $x $y head [lindex $rows $i+1]; incr y 24; incr i 2; continue}
            say {
                set l [text $x [expr {$y+8}] sub [lindex $rows $i+1]]; $l configure -wraplength $w -justify left; incr y 50; incr i 2; continue
            }
            button {incr y 10; press $x $y $w [expr {$touch ? 50 : 40}] press [lindex $rows $i+1]; incr y [expr {$touch ? 56 : 46}]; incr i 2; continue}
            schemes {
                set k [expr {($w-24)/3}]; set j 0
                foreach {t a b d} {Day #bfbe8f #61b7ff #c9edff Dusk #40402e #1e4165 #0f1b21 Night #17160e #071727 #000000} {
                    set f [new]; canvas $f -width $k -height 62 -highlightthickness 0 -borderwidth 0 -background $d; set px [expr {$x+$j*($k+12)}]
                    $f create polygon 0 0 [expr {$k*.35}] 0 [expr {$k*.2}] 62 0 62 -fill $a; $f create polygon [expr {$k*.35}] 0 [expr {$k*.65}] 0 [expr {$k*.5}] 62 [expr {$k*.2}] 62 -fill $b
                    set o [new]; frame $o; ztk::class $o add [expr {$t eq ($pal eq "day" ? "Day" : "Night") ? "ring" : "press"}]; place $o -x [expr {$px-4}] -y [expr {$y-4}] -width [expr {$k+8}] -height 98
                    place $f -x $px -y $y -width $k -height 62; raise $f
                    set l [text [expr {$px+$k/2}] [expr {$y+78}] row $t -anchor center]; raise $l; incr j
                }
                incr y 100; incr i 2; continue
            }
            wide {choice $r [expr {$y+$mid}] $w [lindex $rows $i+1] [lindex $rows $i+2]; incr y $rowh; incr i 3; continue}
            on {lassign [lrange $rows $i+1 $i+3] t s v; name $x $y $rowh $t $s; switch_ $r [expr {$y+$mid}] $v; incr i 4}
            step {lassign [lrange $rows $i+1 $i+3] t s v; name $x $y $rowh $t $s; stepper $r [expr {$y+$mid}] $v 84; incr i 4}
            to {
                lassign [lrange $rows $i+1 $i+3] t s v; name $x $y $rowh $t $s; incr i 4
                set k [new]; label $k -image i-next; place $k -x [expr {$r-8}] -y [expr {$y+$mid}] -anchor center; text [expr {$r-26}] [expr {$y+$mid}] val $v -anchor e
            }
            state {
                # The word says the state, and the sign has another shape for each one.
                lassign [lrange $rows $i+1 $i+4] t s v good; name $x $y $rowh $t $s; incr i 5
                set c [new]; canvas $c -width 14 -height 14 -highlightthickness 0 -borderwidth 0 -background $C(card)
                switch $good {1 {$c create oval 2 2 12 12 -fill $C(ink)} 0 {$c create line 3 3 11 11 -width 2.5 -fill $C(ink); $c create line 11 3 3 11 -width 2.5 -fill $C(ink)} 2 {$c create oval 2 2 12 12 -outline $C(ink) -width 2 -fill {}}}
                set l [text $r [expr {$y+$mid-11}] sub $v -anchor e]; place $c -in $l -relx 0 -x -6 -rely .5 -anchor e
            }
        }
        incr y $rowh; if {$i < [llength $rows] && [lindex $rows $i] ni {head button say}} {rule $x $y $w}
    }
}

# How another vessel passes: its place is DX DY of the chart screen, and the
# numbers follow from it, so that the list agrees with the chart.
proc pass {dx dy course speed} {
    set m [expr {156543.03392*cos(38.967*acos(-1)/180)/2**15.8}]; set d [expr {acos(-1)/180}]
    set x [expr {$dx*$m}]; set y [expr {-$dy*$m}]
    set vx [expr {.5144*($speed*sin($course*$d)-5.2*sin(327*$d))}]; set vy [expr {.5144*($speed*cos($course*$d)-5.2*cos(327*$d))}]
    set t [expr {-($x*$vx+$y*$vy)/($vx*$vx+$vy*$vy)}]; set far [expr {hypot($x,$y)}]
    set cpa [expr {$t > 0 ? hypot($x+$t*$vx,$y+$t*$vy) : $far}]
    list [expr {$far/1852}] [expr {round(atan2($x,$y)/$d)%360}] $cpa [expr {$t/60}]
}
proc allVessels {} {
    global W small rowh C alarm
    set rh [expr {$rowh+14}]; set y 62; set c2 [expr {$W*.5}]; set c3 [expr {$W-24}]
    text 20 $y head "Closest pass first"; text $c3 $y head "Passes you at" -anchor ne; incr y 26; set L {}
    foreach {n dx dy co sp} {"Thunder Bay" -136 -232 180 4.0 Osprey 150 -90 262 2.0 "Harbor Queen" -300 -330 20 0.0 "Bay Runner" 330 60 205 3.0} {lappend L [list $n $sp {*}[pass $dx $dy $co $sp]]}
    foreach v [lsort -real -index 4 $L] {
        lassign $v n sp far dir cpa t; set bad [expr {$cpa < 300 && $t > 0 && $t < 5}]
        name [expr {$bad ? 54 : 20}] $y $rh $n "[format %.2f $far] nm at [format %03d $dir]°, [expr {$sp ? "[format %.1f $sp] kn" : "not moving"}]"
        if {$bad} {set k [new]; label $k -image badsign; ztk::class $k add badtext; place $k -x 34 -y [expr {$y+$rh/2}] -anchor center}
        set a [text $c3 [expr {$y+$rh/2-11}] num [expr {$t > 0 ? "[expr {round($cpa/10)*10}] m" : "Going away"}] -anchor e]; if {$bad} {ztk::class $a add badtext}
        if {$t > 0} {text $c3 [expr {$y+$rh/2+12}] sub "in [expr {max(1,round($t))}] min" -anchor e}
        incr y $rh; rule 20 $y [expr {$W-40}]
    }
    set hb [expr {$::touch ? 50 : 40}]; press 20 [expr {$y+16}] [expr {$W-40}] $hb press "Alarms: closer than 300 m, in 5 minutes"
}

# The first start has no chart, so only water is behind it.
proc setup {step} {
    global D C small touch m W
    foreach g [winfo children .] {place forget $g}
    place [frame .water -background $C(middle)] -relwidth 1 -relheight 1
    set W [expr {$small ? $D(w) : $step eq "waters" ? 860 : 560}]; set h [expr {$small ? $D(h)-54 : 620}]
    frame .p; ztk::class .p add sheet; place .p -x [expr {($D(w)-$W)/2}] -y [expr {$small ? 54 : ($D(h)-$h)/2}] -width $W -height $h
    set x [expr {$small ? 20 : 36}]; set w [expr {$W-2*$x}]; set yb [expr {$h-($small ? 34 : 28)-54}]; set k [expr {($w-12)/2}]
    set say [list -wraplength $w -justify left]
    text $x 28 head [dict get {welcome "Step 1 of 4" source "Step 2 of 4" waters "Step 2 of 4" terms "Step 2 of 4" ready "Step 4 of 4" depths "Step 3 of 4"} $step]
    text $x 52 big [dict get {welcome "Welcome aboard" source "Which charts?" waters "Which waters?" terms "Charts of NOAA" ready "Getting ready" depths "Your boat"} $step]
    switch $step {
        waters - terms - ready {setup2 $step}
        welcome {
            [text $x 104 val "Lookout draws nautical charts, and shows your boat and the vessels near you."] configure {*}$say
            set f [new]; frame $f; ztk::class $f add press; place $f -x $x -y 176 -width $w -height 150
            text [expr {$x+16}] 190 row "Not a certified system"
            [text [expr {$x+16}] 218 sub "Lookout is a prototype. It does not replace the charts that the rules ask for. Always have official charts aboard."] configure -wraplength [expr {$w-32}] -justify left
            press $x [expr {$yb-64}] $w 54 main "Set up"; press $x $yb $w 54 press "Later"
        }
        source {
            [text $x 104 val "You can add the others at any time."] configure {*}$say; set y 150
            foreach {t s c} {"Free charts of the United States" "From NOAA. You choose the waters." main "Files on this device" "Charts that you have already" press "A chart from the internet" "The whole world. Needs a connection." press} {
                set f [new]; frame $f; ztk::class $f add [expr {$c eq "main" ? "ring" : "press"}]; place $f -x $x -y $y -width $w -height 84
                name [expr {$x+18}] $y 84 $t $s; if {$c eq "main"} {set q [new]; label $q -image i-check; place $q -x [expr {$x+$w-24}] -y [expr {$y+42}] -anchor center}
                incr y 96
            }
            press $x $yb $k 54 press "Back"; press [expr {$x+$k+12}] $yb $k 54 main "Go on"
        }
        depths {
            [text $x 104 val "From these two numbers, the chart marks the water that is too shallow for you."] configure {*}$say; set y [expr {$small ? 160 : 146}]; set r [expr {$x+$w}]
            name $x $y 64 "Draft" "Water to keel"; stepper $r [expr {$y+32}] "1.4 m" 84; incr y 64; rule $x $y $w
            name $x $y 64 "Room below" "Under the keel"; stepper $r [expr {$y+32}] "0.6 m" 84; incr y 64; rule $x $y $w
            text $x [expr {$y+18}] row "You need 2 m of water"
            preview $x [expr {$y+50}] $w 92 "2 m" "5 m"
            [text $x [expr {$y+152}] sub "Left of the thick line is too shallow for you. When a chart has no line at 2 m, it draws the next deeper one, and the settings say which."] configure {*}$say
            press $x $yb $k 54 press "Back"; press [expr {$x+$k+12}] $yb $k 54 main "Go on"
        }
    }
}

# ---- The waters of NOAA. The names and the bounds are those of src/noaa.zig,
# and the coast is the one that the app has inside.
set waters {
    Northeast "Maine to New Jersey" {-74.5 39.6 -66.9 45.2} Mid-Atlantic "New Jersey to North Carolina" {-78.5 33.8 -73.4 40.6}
    Southeast "South Carolina to Florida, Puerto Rico" {-83.4 24.2 -75.0 33.9} "Gulf Coast" "Florida to Texas, and the rivers" {-97.4 25.8 -81.0 31.4}
    "Great Lakes" "All five, and the St Lawrence" {-92.4 41.2 -76.0 49.0} California "The whole coast" {-125.0 32.5 -117.1 42.0}
    "Pacific Northwest" "Oregon and Washington" {-125.4 42.0 -122.0 49.0} "Pacific Islands" "Hawaii, Guam, American Samoa" {} Alaska "All of Alaska" {}
}
proc coast {x y w} {
    global C env waters
    set f [open $env(HERE)/coast]; set L [split [string trim [read $f]] \n]; close $f
    set h [expr {round($w*[lindex $L end 1])}]; set c [new]
    canvas $c -width $w -height $h -highlightthickness 0 -borderwidth 0 -background $C(deep)
    foreach l [lrange $L 0 end-1] {$c create polygon [lmap v [lrange $l 1 end] {expr {$v*$w}}] -outline {} -fill [expr {[lindex $l 0] eq "land" ? $C(land) : $C(deep)}]}
    set my {{la} {expr {(1-asinh(tan($la*acos(-1)/180))/acos(-1))/2}}}
    foreach {t s b} $waters {
        if {$b eq ""} continue
        lassign $b x0 y0 x1 y1; set p {}
        foreach {lo la} [list $x0 $y1 $x1 $y0] {lappend p [expr {($lo+127.5)/62*$w}] [expr {([apply $my $la]-[apply $my 50.5])*360/62*$w}]}
        set on [expr {$t eq "Mid-Atlantic"}]
        $c create rectangle {*}$p -outline [expr {$on ? $C(go) : $C(ink)}] -width [expr {$on ? 4 : 1.5}] -fill {}
        if {$on} {
            lassign $p a b2 e g; set a [expr {($a+$e)/2}]; set b2 [expr {($b2+$g)/2}]
            $c create oval [expr {$a-10}] [expr {$b2-10}] [expr {$a+10}] [expr {$b2+10}] -fill $C(go) -outline {} -width 0
            $c create line [expr {$a-5}] $b2 [expr {$a-1}] [expr {$b2+4}] [expr {$a+5}] [expr {$b2-4}] -fill [expr {$::pal eq "day" ? "#ffffff" : "#e0c9a6"}] -width 2.5
        }
    }
    place $c -x $x -y $y -width $w -height $h; return $h
}
proc waterPage {x y w to} {
    global waters touch small
    if {$small} {incr y [coast $x $y $w]; incr y 6; set h 54} else {coast $x $y 420; incr x 448; incr w -448; set y 40; set h 50}
    foreach {t s b} $waters {
        if {$y+$h > $to} {text $x [expr {$y+4}] sub "Below: Pacific Northwest, Pacific Islands, Alaska"; break}
        name $x $y $h $t $s; set on [expr {$t eq "Mid-Atlantic"}]
        set f [new]; frame $f; ztk::class $f add [expr {$on ? "main" : "press"}]; ztk::style add "$f { border-radius: 8px; }"
        if {$on} {label $f.i -image i-check; ztk::style add "$f.i { color: var(--goink); }"; place $f.i -relx .5 -rely .5 -anchor center}
        place $f -x [expr {$x+$w}] -y [expr {$y+$h/2}] -anchor e -width 28 -height 28
        incr y $h; if {$y+$h <= $to} {rule $x $y $w}
    }
}

# ---- More steps of the first start
proc setup2 {step} {
    global W D small C
    upvar 1 x x w w yb yb k k h h say say
    switch $step {
        waters {waterPage $x 108 $w [expr {$small ? $yb-58 : $yb-20}]; text $x [expr {$small ? $yb-32 : 420}] row "118 charts, 96 MB"; press $x $yb $k 54 press "Back"; press [expr {$x+$k+12}] $yb $k 54 main "Get them"}
        terms {
            [text $x 104 val "The charts are free, and they come with three rules."] configure {*}$say; set y 164
            foreach {t s} {"Keep them new" "NOAA has new editions each week. You are the one who must have the newest." "No promise" "NOAA gives no warranty, and is not liable for what happens with them." "The full text counts" "This page is only a summary."} {
                text $x $y row $t; [text $x [expr {$y+26}] sub $s] configure {*}$say; incr y 84
            }
            press $x $y $w 50 press "Read the full agreement"
            press $x $yb $k 54 press "No, go back"; press [expr {$x+$k+12}] $yb $k 54 main "I agree"
        }
        ready {
            [text $x 104 val "About 3 minutes left. You can look at the chart now, and the rest comes by itself."] configure {*}$say; set y 170
            foreach {t s part} {"Download" "118 of 118" 1 "Wide charts, for the way" "18 of 18" 1 "Coast and bays" "12 of 40" .3 "Harbors" "Waits" 0} {
                text $x $y row $t; text [expr {$x+$w}] $y val $s -anchor ne
                set f [new]; frame $f; ztk::class $f add rule; place $f -x $x -y [expr {$y+30}] -width $w -height 6
                if {$part > 0} {set f [new]; frame $f -background $C(go); place $f -x $x -y [expr {$y+30}] -width [expr {$w*$part}] -height 6}
                incr y 62
            }
            press $x [expr {$yb-64}] $w 54 main "Look at the chart"; press $x $yb $w 54 press "Stop, and keep what is ready"
        }
    }
}

# ---- Before a plugin is installed: what it may do, and nothing happens before
proc consent {} {
    global W
    text 20 72 row "Tide Clock 1.2"; text 20 98 sub "From tide-clock.lkplug on this device"
    text 20 136 head "It may"; set y 162
    foreach t {"Draw on the chart" "Read your instruments" "Fetch data from: tides.example.com"} {
        set k [new]; label $k -image i-check; place $k -x 32 -y [expr {$y+16}] -anchor center; text 54 [expr {$y+16}] row $t -anchor w; incr y 38
    }
    text 20 [expr {$y+14}] head "It asks for nothing else"; incr y 42
    [text 20 $y sub "You can take each of these away later, on the page Plugins. Lookout did not check this plugin."] configure -wraplength [expr {$W-40}] -justify left
    set k [expr {($W-52)/2}]; press 20 [expr {$y+58}] $k 50 press "Cancel"; press [expr {32+$k}] [expr {$y+58}] $k 50 main "Install"
}

# ---- Go to a place: a position, or one of the markers
proc goTo {} {
    global W rowh
    set f [new]; frame $f; ztk::class $f add ring; place $f -x 20 -y 72 -width [expr {$W-40}] -height 54
    text 36 99 num "38 58.3 N 76 27.7 W" -anchor w
    name 20 134 $rowh "38°58.30'N  76°27.70'W" "0.29 nm from the boat, at 341°"; press [expr {$W-20-84}] [expr {134+($rowh-44)/2}] 84 44 main "Go"
    [text 20 [expr {142+$rowh}] sub "Also good: 38.9717, -76.4617"] configure -wraplength [expr {$W-40}] -justify left
    set y [expr {184+$rowh}]; text 20 $y head "Your markers"; incr y 24
    foreach {t s} {"Crab pots" "0.18 nm at 015°" "Good anchorage" "1.4 nm at 214°" "Mark 3" "2.2 nm at 140°"} {
        name 20 $y $rowh $t $s; set k [new]; label $k -image i-next; place $k -x [expr {$W-28}] -y [expr {$y+$rowh/2}] -anchor center
        incr y $rowh; rule 20 $y [expr {$W-40}]
    }
}
