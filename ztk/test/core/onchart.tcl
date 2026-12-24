# The features on the chart with the real core and a real chart: the gestures, the
# readouts, and the report of an object.
#
#   LOOKOUT_COPY=1 lookout test/core/onchart.tcl US5MD1MC.pmtiles
#
# It needs a window. With ZTK_HEADLESS a timer runs at once, so a double tap is
# two taps, and a drag has no speed.
#
# It presses, drags, and types as a person does. One line for each feature: the ID
# of ztk/features.md, "ok" or "FAILED", and what it saw. The places are in
# US5MD1MC, the chart of Annapolis from NOAA. The features that need a boat are
# in withboat.tcl.

lassign $argv chart
set root [file dirname [file dirname [file dirname [file normalize [info script]]]]]
set argv [list $chart]
source [file join $root app main.tcl]
source [file join $root test drive.tcl]
set drive::touch 1
set folder ""
source [file join $root test core pressed.tcl]

if {![until {[lookout::chart state] eq "open"}]} { puts "chart.open-view FAILED the chart does not open"; exit 1 }
wait 1500
if {[winfo exists .start]} start::close
hide
# As small as a phone, also on a system where the smallest window is larger
wm minsize . 320 480
wm geometry . 1280x800
lookout::chart follow 0
proc goto {lon lat zoom {turn 0}} { lookout::chart go $lon $lat -zoom $zoom -rotation $turn; wait 200; still }
proc home {} { pick::close; goto -76.4735 38.9665 14 }
proc near {a b part} { expr {abs($a - $b) <= abs($b) * $part} }

# ---- The hand on the chart

feature chart.pan {
    home
    set p [ask lookout::chart place 500 300]
    finger down 0 500 300 move 0 520 310
    foreach i {1 2 3 4 5} { finger move 0 [expr {520 + $i * 30}] [expr {310 + $i * 20}]; wait 30 }
    wait 300
    set off [points $p [ask lookout::chart place 670 410]]
    finger up 0 670 410
    if {$off > 1.5} { error "the place under the finger is $off points away" }
    set _ "the place stays under the finger, [format %.1f $off] points off after 200"
}
feature chart.fling {
    home
    finger down 0 700 300
    for {set i 1} {$i <= 8} {incr i} { wait 12; finger move 0 [expr {700 - $i * 30}] 300 }
    finger up 0 460 300
    set before [view 0]
    set end [expr {[clock milliseconds] + 1500}]
    while {[view 0] == $before && [clock milliseconds] < $end} { wait 10 }
    if {[view 0] == $before} { error "the chart stopped with the finger" }
    finger down 0 500 300 up 0 500 300
    wait 200
    set now [view 0]
    wait 400
    if {[view 0] != $now} { error "a new press did not stop it" }
    pick::close
    set _ "the chart goes on after the finger, and a new press stops it"
}
feature chart.pinch-zoom {
    home
    set z [view 2]
    set p [ask lookout::chart place 500 300]
    finger down 0 400 300 down 1 600 300
    foreach d {110 130 150 170 190 200} { finger move 0 [expr {500 - $d}] 300 move 1 [expr {500 + $d}] 300; wait 20 }
    wait 200
    set off [points $p [ask lookout::chart place 500 300]]
    finger up 0 300 300 up 1 700 300
    still
    if {abs([view 2] - $z - 1) > .05} { error "twice the distance of the fingers is [expr {[view 2] - $z}] levels" }
    if {$off > 2} { error "the middle of the fingers moved $off points" }
    if {[turned] > .1} { error "it turned the chart by [turned]" }
    set _ "twice the distance is one level, and the place between the fingers stays"
}
feature chart.double-zoom {
    home
    set n [lookout::chart scale]
    # With ZTK_HEADLESS a timer runs at once, so nothing waits between the taps.
    finger down 0 640 300 up 0 640 300 down 0 640 300 up 0 640 300
    wait 600
    still
    if {![near [lookout::chart scale] [expr {$n / 2}] .02]} { error "from $n to [lookout::chart scale]" }
    if {[pick::shown]} { error "it opened a report too" }
    set _ "1:[expr {round($n)}] to 1:[expr {round([lookout::chart scale])}], and no report opens"
}
feature chart.two-finger-tap {
    home
    set n [lookout::chart scale]
    finger down 0 560 300 down 1 700 300
    wait 40
    finger up 0 560 300 up 1 700 300
    wait 500
    still
    if {![near [lookout::chart scale] [expr {$n * 2}] .02]} { error "from $n to [lookout::chart scale]" }
    set _ "1:[expr {round($n)}] to 1:[expr {round([lookout::chart scale])}]"
}
feature chart.twist {
    home
    finger down 0 500 300 down 1 700 300
    for {set d 3} {$d <= 60} {incr d 3} {
        set a [expr {$d * acos(-1) / 180}]
        finger move 0 [expr {600 - 100 * cos($a)}] [expr {300 - 100 * sin($a)}] move 1 [expr {600 + 100 * cos($a)}] [expr {300 + 100 * sin($a)}]
        wait 10
        if {$d == 12} { set early [turned] }
    }
    finger up 0 550 213 up 1 650 387
    still
    if {$early > .5} { error "a turn of 12 degrees turned the chart by $early" }
    if {abs([turned] - 42) > 3} { error "60 degrees turned the chart by [turned]" }
    set _ "12 degrees do nothing, and 60 degrees turn the chart by [expr {round([turned])}]"
}
feature chart.north-up {
    if {[turned] < 5} { goto -76.4735 38.9665 14 40 }
    set was [turned]
    press "Turn north up"
    need "north is up" {[turned] < .05} 5000
    set _ "from [expr {round($was)}] degrees to 0 with the button of the compass"
}
feature chart.compass {
    goto -76.4735 38.9665 14 90
    need "the button has its name" {[drive::sees "Turn north up"]} 3000
    set side [icon-north cget -data]
    goto -76.4735 38.9665 14 0
    need "the needle turned" {[icon-north cget -data] ne $::side} 3000
    if {![drive::sees "Turn with the boat"]} { error "the name of the button did not change" }
    set _ "the needle turns with the chart, and the button says what it does"
}
feature chart.wheel-zoom {
    home
    set drive::touch 0
    set z [view 2]
    set p [ask lookout::chart place 420 260]
    ztk::inject . motion 420 260
    ztk::inject . wheel 420 260 120
    wait 300
    still
    set drive::touch 1
    if {[view 2] <= $z} { error "zoom $z and then [view 2]" }
    set off [points $p [ask lookout::chart place 420 260]]
    if {$off > 2} { error "the place under the pointer moved $off points" }
    set _ "one step of the wheel is [format %.2f [expr {[view 2] - $z}]] levels, and the place under the pointer stays"
}
feature chart.zoom-buttons {
    home
    set n [lookout::chart scale]
    press "Zoom in"
    need "it is twice as large" {[near [lookout::chart scale] [expr {$::n / 2}] .02]} 5000
    press "Zoom out"
    need "it is as before" {[near [lookout::chart scale] $::n .02]} 5000
    set _ "\"Zoom in\" and \"Zoom out\", one level each"
}
feature chart.fit {
    goto -70 41 12
    commands::run fit
    wait 400
    still
    if {abs([view 0] + 76.47) > .2 || abs([view 1] - 38.96) > .2} { error "it shows [lookout::chart view]" }
    set _ "from 500 km away back to the whole chart, 1:[expr {round([lookout::chart scale])}]"
}
feature chart.scale-entry {
    home
    press "Change the scale"
    need "the field is there" {[winfo exists .goto]} 3000
    foreach n {Berthing Harbor Approach Coastal General} { if {[lsearch -glob [drive::names] "$n, *"] < 0} { error "no button $n" } }
    press "Harbor, [lookout::format scale 12000]"
    need "1:12,000" {[near [lookout::chart scale] 12000 .01]} 5000
    foreach {text n} {25,000 25000 1:25k 25000 {1 : 40 000} 40000} {
        goto::close
        press "Change the scale"
        drive::fill Scale $text
        press Show -in .goto
        need "\"$text\" is 1:$n" "\[near \[lookout::chart scale\] $n .01\]" 5000
    }
    still
    set n [lookout::chart scale]
    goto::close
    press "Change the scale"
    drive::fill Scale "about five"
    press Show -in .goto
    wait 300
    set words [.goto.sub cget -text]
    goto::close
    if {![near [lookout::chart scale] $n .001]} { error "a wrong text changed the scale" }
    if {![string match "This is not a scale*" $words]} { error "it says \"$words\"" }
    set _ "5 buttons, 3 ways to type it, and \"about five\" is refused with words"
}
feature chart.goto {
    home
    set n [lookout::chart scale]
    set count 0
    foreach {text lon lat} {
        "38 58.3 N 76 27.7 W" -76.46167 38.97167
        "38.9717, -76.4617" -76.4617 38.9717
        "38°58.3'N 76°27.7'W" -76.46167 38.97167
        "N 38 58.3 W 76 27.7" -76.46167 38.97167
        "38-58.3 N, 76-27.7 W" -76.46167 38.97167
    } {
        home
        commands::run goto
        drive::fill Position $text
        press Go -in .goto
        wait 300
        still
        set there [expr {abs([view 0] - $lon) < .0005 && abs([view 1] - $lat) < .0005}]
        set at [lookout::chart view]
        goto::close
        if {!$there} { lappend wrong "\"$text\" goes to [lrange $at 0 1]" } else { incr count }
    }
    if {[info exists wrong]} { error "$count of 5 are right. [join $wrong {; }]" }
    if {![near [lookout::chart scale] $n .001]} { error "the scale changed" }
    set _ "5 ways to type a position, and the scale stays"
}

# ---- The readouts

feature hud.scale {
    set seen {}
    foreach z {10 13 16} {
        goto -76.4735 38.9665 $z
        set want [lookout::format scale [lookout::chart scale]]
        if {![drive::sees $want]} { error "no \"$want\" on the screen" }
        lappend seen $want
    }
    join $seen ", "
}
feature hud.band {
    set seen {}
    foreach n {2000 12000 50000 150000 700000} {
        lookout::chart go -76.4735 38.9665 -scale $n
        wait 200
        still
        set word [lookout::format band [lookout::chart scale]]
        if {![drive::sees $word]} { error "no \"$word\" on the screen at 1:$n" }
        if {$word ni $seen} { lappend seen $word }
    }
    if {[llength $seen] != 5} { error "only $seen" }
    join $seen ", "
}
feature hud.overscale {
    home
    if {[lsearch -glob [drive::names] "Zoomed in*"] >= 0} { error "the mark is there at 1:[lookout::chart scale]" }
    goto -76.4735 38.9665 18
    set words [lsearch -inline -glob [drive::names] "Zoomed in*"]
    if {$words eq ""} { error "no mark at 1:[lookout::chart scale]" }
    home
    if {[lsearch -glob [drive::names] "Zoomed in*"] >= 0} { error "the mark stays" }
    set _ "\"$words\", and it goes with the zoom"
}
feature hud.scale-bar {
    set worst 0
    foreach z {8 10.3 12.6 14.9 17.2} {
        goto -76.4735 38.9665 $z
        set bar $hud::scale.bar
        regexp {^([\d.]+) (k?m)$} [$hud::scale.distance cget -text] - number unit
        set meters [expr {$number * ($unit eq "km" ? 1000 : 1)}]
        set y [expr {300}]
        lassign [ask lookout::chart place 300 $y] lon0 lat0
        lassign [ask lookout::chart place 500 $y] lon1 lat1
        set each [expr {abs($lon1 - $lon0) * 111319.5 * cos($lat0 * acos(-1) / 180) / 200}]
        set off [expr {abs([winfo width $bar] * $each / $meters - 1)}]
        set worst [expr {max($worst, $off)}]
        if {$off > .012 + .5 / [winfo width $bar]} { error "at zoom $z the bar of $number $unit is [format %.1f [expr {$off * 100}]] percent off" }
    }
    set _ "at 5 scales the bar is as long as it says, at most [format %.1f [expr {$worst * 100}]] percent off"
}
feature hud.cross {
    home
    finger down 0 500 300
    foreach i {1 2 3 4 5 6} { finger move 0 [expr {500 + $i * 12}] 300; wait 30 }
    wait 300
    finger up 0 572 300
    need "the cross has its card" {[winfo exists .chart.crosscard] && [winfo manager .chart.crosscard] ne "" && [.chart.crosscard.text cget -text] ne ""} 5000
    still
    wait 300
    set at [ask lookout::chart place {*}[hud::Middle]]
    set want [lookout::format position {*}$at -short 1]
    set said [lindex [split [.chart.crosscard.text cget -text] \n] 0]
    if {$said ne $want} { error "it says $said, and it is on $want" }
    set _ "after a drag it says its place, $said"
}
feature hud.no-gps {
    press "Connect a position"
    need "the page opens" {[page::at] eq "Boat data"} 3000
    hide
    set _ "\"Connect a position\" opens \"Boat data\""
}
# The mean of the light of the window, from 0 to 255
proc light {} {
    image create photo ::seen -data [ztk::snapshot .]
    set sum 0
    set n 0
    for {set x 10} {$x < [image width ::seen]} {incr x 23} {
        for {set y 10} {$y < [image height ::seen]} {incr y 19} { incr sum [tcl::mathop::+ {*}[lrange [::seen get $x $y] 0 2]]; incr n 3 }
    }
    image delete ::seen
    expr {$sum / double($n)}
}
feature hud.night {
    home
    show Settings
    wait 500
    set day [light]
    lookout::mariner set scheme night
    wait 2500
    set night [light]
    lookout::mariner set scheme day
    wait 1500
    hide
    if {$night > $day * .35} { error "the light is [expr {round($day)}] by day and [expr {round($night)}] at night" }
    set _ "with a page open the light of the window goes from [expr {round($day)}] to [expr {round($night)}] of 255"
}
feature hud.narrow {
    home
    wm geometry . 360x640
    wait 800
    set cut {}
    foreach w [drive::Widgets] {
        if {![winfo viewable $w] || [drive::Name $w] eq "" || [winfo class $w] ni {Button Label}} continue
        set x [expr {[winfo rootx $w] - [winfo rootx .]}]
        if {$x < 0 || $x + [winfo width $w] > 360 || [winfo width $w] < [winfo reqwidth $w] - 1} { lappend cut "[drive::Name $w] at $x, [winfo width $w] of [winfo reqwidth $w] wide" }
    }
    set names [drive::names]
    wm geometry . 1280x800
    wait 800
    if {$cut ne ""} { error [join $cut "; "] }
    set _ "at 360 points nothing is cut: [join $names {, }]"
}

# ---- The report

# A tap on the chart at LON LAT, which goes to the middle first
proc tap {lon lat {zoom 16}} {
    pick::close
    goto $lon $lat $zoom
    finger down 0 640 400 up 0 640 400
    need "a report" {[pick::shown]} 5000
    wait 300
}
feature pick.open {
    # A light of the entrance of Chesapeake Harbor
    set at {}
    goto -76.4660 38.9597 17
    for {set y 100} {$y < 640 && $at eq ""} {incr y 12} {
        for {set x 200} {$x < 1000 && $at eq ""} {incr x 12} {
            set p [ask lookout::chart place $x $y]
            foreach f [ask lookout::pick at {*}$p] { if {[dict get $f class] eq "LIGHTS"} { set at $p; set light $f; break } }
        }
    }
    if {$at eq ""} { error "no light in the view" }
    tap {*}$at 17
    set all [lmap t $pick::things { dict get $t title }]
    if {[dict get $light title] ni $all} { error "the report has [join $all {, }] and not [dict get $light title]" }
    set rows [llength [dict get [lindex $pick::things 0] rows]]
    set _ "a tap on a light: \"[.report.title cget -text]\", \"[.report.sub cget -text]\", $rows rows"
}
feature pick.list {
    set n [llength $pick::things]
    if {$n < 2} { error "only $n object" }
    set first [.report.title cget -text][.report.rows get 1.0 end]
    press "[expr {$n - 1}] more here"
    if {"[.report.title cget -text][.report.rows get 1.0 end]" eq $first} { error "the second one is the same" }
    set _ "$n objects, and the button goes to the next one"
}
feature pick.source {
    press "Data of the chart"
    wait 200
    set text [.report.rows get 1.0 end]
    set n 0
    foreach r [dict get [lindex $pick::things $pick::index] source] {
        foreach part [dict values $r] { if {$part ne "" && [string first $part $text] < 0} { error "\"$part\" is not in the report" } }
        incr n
    }
    if {!$n} { error "no data" }
    press "Hide the data of the chart"
    set _ "$n attributes of S-57 behind the button"
}
feature pick.copy {
    clipboard clear
    press Copy
    set text [clipboard get]
    set thing [lindex $pick::things $pick::index]
    foreach part [list [dict get $thing title] {*}[lmap r [dict get $thing rows] { dict get $r value }]] { if {[string first $part $text] < 0} { error "\"$part\" is not in it" } }
    set _ "[llength [split $text \n]] lines, with the title and each row"
}
feature pick.keys {
    set n [llength $pick::things]
    set was $pick::index
    focus .chart
    event generate .chart <Key-Down>
    update
    if {$pick::index == $was} { error "Down did nothing" }
    event generate .chart <Key-Escape>
    wait 300
    if {[pick::shown]} { error "Escape did not close it" }
    set _ "Down goes to the next object, and Escape closes the report"
}
feature pick.place {
    set out {}
    foreach size {1280x800 360x640} {
        wm geometry . $size
        wait 600
        lassign [split $size x] w h
        goto {*}$at 16
        finger down 0 [expr {$w / 2}] [expr {$h / 2}] up 0 [expr {$w / 2}] [expr {$h / 2}]
        need "a report" {[pick::shown]} 5000
        wait 900
        lassign [list [winfo x .report] [winfo y .report] [winfo width .report] [winfo height .report]] x y rw rh
        if {$x < 0 || $y < 0 || $x + $rw > $w || $y + $rh > $h} { error "at $size the report is at $x $y, $rw by $rh" }
        lassign [dict get [lookout::chart pins] report] px py
        if {$px >= $x && $px < $x + $rw && $py >= $y && $py < $y + $rh} { error "at $size the report covers the object at $px $py" }
        lappend out "$size: $rw by $rh"
        pick::close
    }
    wm geometry . 1280x800
    wait 400
    set _ "it never covers the object ([join $out {, }])"
}
feature pick.notes {
    set found ""
    home
    for {set y 60} {$y < 640 && $found eq ""} {incr y 40} {
        for {set x 160} {$x < 1200 && $found eq ""} {incr x 40} {
            set p [ask lookout::chart place $x $y]
            foreach f [ask lookout::pick at {*}$p] { if {[dict get $f notes] ne ""} { set found $p; break } }
        }
    }
    if {$found eq ""} { error "no object with a note in the view" }
    tap {*}$found 14
    set note ""
    foreach t $pick::things { if {[dict get $t notes] ne ""} { set note [lindex [dict get $t notes] 0]; break } }
    if {$note eq ""} { error "the tap found none" }
    for {set i 0} {$i < [llength $pick::things] && [string first $note [.report.rows get 1.0 end]] < 0} {incr i} { pick::Next }
    if {[string first $note [.report.rows get 1.0 end]] < 0} { error "the note is not in the report" }
    pick::close
    set _ "\"[string range $note 0 70]\""
}
puts "$checks checks, $bad failed"
exit [expr {$bad > 0}]
