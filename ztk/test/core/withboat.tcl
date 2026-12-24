# The features that need a boat, with the real core, the real plugins, a real
# chart, and the pretended boat of boat.py:
#
#   ZTK_HEADLESS= LOOKOUT_COPY=1 LIMIT=400 QUIET=150 \
#       test/core/boat.py lookout test/core/withboat.tcl US5MD1MC.pmtiles
#   ZTK_HEADLESS= LOOKOUT_COPY=1 LIMIT=400 QUIET=90 MOVE=1 (the same) US5MD1MC.pmtiles move
#
# The boat of the first run lies still, with a vessel that comes near, and after
# QUIET seconds it sends nothing. The one of the second run moves, first east and
# then south. One line for each feature, as in switches.tcl.

lassign $argv chart moves
set root [file dirname [file dirname [file dirname [file normalize [info script]]]]]
set argv [list $chart]
source [file join $root app main.tcl]
source [file join $root test drive.tcl]
set drive::touch 1
set folder ""
source [file join $root test core pressed.tcl]

if {![until {[lookout::chart state] eq "open"}]} { puts "chart.open-view FAILED the chart does not open"; exit 1 }
wait 1000
if {[winfo exists .start]} start::close
hide
wm geometry . 1280x800

proc boat {key} { dict get [lookout::boat position] $key }
proc number {path} { lindex [lookout::boat value $path] 0 }
proc apart {a b} { set d [expr {fmod(abs($a - $b), 360)}]; expr {min($d, 360 - $d)} }
# Where a place is on the screen now
proc at {lon lat} {
    lookout::chart pin probe $lon $lat
    until {[dict exists [lookout::chart pins] probe]} 2000
    wait 80
    set p [lookout::chart pins]
    lookout::chart unpin probe
    if {[dict exists $p probe]} { return [dict get $p probe] }
    return {-1 -1}
}
if {![until {[dict get [lookout::boat position] state] eq "live"} 30000]} { puts "hud.position FAILED no boat comes"; exit 1 }

if {$moves eq "move"} {
    feature chart.follow {
        lookout::chart go [boat lon] [boat lat] -zoom 14 -rotation 0
        lookout::chart follow 0
        need "the button" {[drive::sees "Back to boat"]} 5000
        press "Back to boat"
        need "it follows" {[lookout::chart follow] eq "on"} 3000
        wait 2500
        set from [boat lat]
        lassign [at [boat lon] [boat lat]] x0 y0
        need "the boat sails 400 m" {abs([boat lat] - $::from) > .004} 30000
        lassign [at [boat lon] [boat lat]] x1 y1
        if {hypot($x1 - $x0, $y1 - $y0) > 25} { error "the boat went from $x0 $y0 to $x1 $y1 on the screen" }
        finger down 0 500 300
        foreach i {1 2 3 4 5} { finger move 0 [expr {500 + $i * 20}] 300; wait 20 }
        wait 200
        finger up 0 600 300
        need "a drag ends it" {[lookout::chart follow] eq "off"} 3000
        set _ "the boat stays at one place of the screen while it sails, and a drag ends it"
    }
    feature chart.course-up {
        press "Turn with the boat"
        need "the chart turns with the boat" {[lookout::chart courseup] eq "on"} 3000
        need "the course is up" {[apart [view 3] 180] < 3} 10000
        press "Back to boat"
        still
        lassign [at [boat lon] [boat lat]] x0 y0
        lassign [at [boat lon] [expr {[boat lat] - .003}]] x1 y1
        if {$y1 >= $y0 || abs($x1 - $x0) > 60} { error "the water before the boat is at $x1 $y1, and the boat at $x0 $y0" }
        set _ "the button of the compass, and the water before the boat is above it"
    }
    feature chart.compass {
        press "Turn north up"
        need "north is up" {[lookout::chart courseup] eq "off" && [turned] < .1} 5000
        set _ "a second press gives north up again"
    }
    puts "$checks checks, $bad failed"
    exit [expr {$bad > 0}]
}

feature hud.position {
    set want [lookout::format position [boat lon] [boat lat]]
    need "the position is on the screen" {[drive::sees "Position of the boat, $::want"]} 5000
    clipboard clear
    press "Position of the boat, $want"
    if {[clipboard get] ne $want} { error "the clipboard has [clipboard get]" }
    set _ "$want, as the core has it, and a press copies it"
}
feature boat.numbers {
    foreach n {"Speed 6.0 kn" "Course 045°" "Depth 4.2 m"} {
        if {[lsearch -glob [drive::names] "[string trim $n]*"] < 0} { error "no \"$n\" in [join [drive::names] {, }]" }
    }
    set _ "6.0 kn, 045°, and 4.2 m, as the boat sends them"
}
feature hud.cross {
    lookout::chart follow 0
    lookout::chart go [boat lon] [boat lat] -zoom 14 -rotation 0
    still
    finger down 0 500 400
    foreach i {1 2 3 4 5 6 7 8} { finger move 0 500 [expr {400 + $i * 20}]; wait 20 }
    wait 200
    finger up 0 500 560
    still
    need "the card says how far the boat is" {[string match "*from the boat*" [.chart.crosscard.text cget -text]]} 5000
    set at [ask lookout::chart place {*}[hud::Middle]]
    lassign [hud::Range [boat lon] [boat lat] {*}$at] meters degrees
    set said [string map {\n ", "} [.chart.crosscard.text cget -text]]
    if {[string first [hud::Miles $meters] $said] < 0} { error "it says \"$said\" and not [hud::Miles $meters]" }
    set _ "\"$said\""
}
feature pick.cross {
    # A light at the entrance of Chesapeake Harbor comes under the cross
    lookout::chart go -76.4660 38.9597 -zoom 16
    still
    set mark ""
    for {set y 100} {$y < 640 && $mark eq ""} {incr y 12} {
        for {set x 200} {$x < 1000 && $mark eq ""} {incr x 12} {
            set p [ask lookout::chart place $x $y]
            foreach f [ask lookout::pick at {*}$p] { if {[dict get $f class] eq "LIGHTS"} { set mark $f; set place $p; break } }
        }
    }
    if {$mark eq ""} { error "no light in the view" }
    # A finger moves the chart until the light is under the cross.
    lookout::chart go {*}$place -zoom 16
    still
    lassign [at {*}$place] px py
    lassign [hud::Middle] mx my
    foreach part {1 2} {
        lassign [at {*}$place] px py
        set dx [expr {$mx - $px}]
        set dy [expr {$my - $py}]
        # The first 10 points of a finger move nothing, so it goes the long way.
        finger down 0 500 300 move 0 530 300
        wait 40
        lassign [at {*}$place] qx qy
        finger move 0 [expr {530 + $mx - $qx}] [expr {300 + $my - $qy}]
        wait 300
        finger up 0 [expr {530 + $mx - $qx}] [expr {300 + $my - $qy}]
        still
    }
    need "the card names it" {[.chart.crosscard.name cget -text] ne ""} 5000
    set name [.chart.crosscard.name cget -text]
    set about [.chart.crosscard.about cget -text]
    press "Open the report: $name"
    need "the report opens" {[pick::shown]} 5000
    set title [.report.title cget -text]
    finger down 0 200 300
    foreach i {1 2 3 4} { finger move 0 [expr {200 + $i * 15}] 300; wait 20 }
    finger up 0 260 300
    need "the next drag closes it" {![pick::shown]} 3000
    set _ "\"$name\", \"$about\". A press on it opens \"$title\", and the next drag closes it"
}
feature ais.target-list {
    commands::run vessels
    need "the list has the vessel" {[drive::sees 367000001]} 15000
    need "the numbers of the vessel" {[lsearch -glob [drive::names] "*away, at *passes at*"] >= 0} 5000
    set _ "367000001: [lsearch -inline -glob [drive::names] "*away, at *passes at*"]"
}
feature ais.locate {
    press 367000001 -role button
    need "the card of the vessel" {[pick::shown]} 8000
    if {[lookout::chart follow] ne "off"} { error "the chart still follows the boat" }
    set _ "the row opens the card: \"[.report.title cget -text]\""
}
feature overlay.pin {
    if {![pick::shown]} { error "no card" }
    set was [.report.rows get 1.0 end]
    need "the data stays live" {[pick::shown] && [.report.rows get 1.0 end] ne $::was} 15000
    set _ "the card is live: [string map {\n ", " \t " "} [string trim [.report.rows get 1.0 4.end]]]"
    pick::close
    set _
}
feature alarm.banner {
    hide
    need "a banner" {[winfo exists .alert]} 20000
    set title [.alert.r1.title cget -text]
    set body [.alert.r1.body cget -text]
    press OK -in .alert
    need "it goes" {![winfo exists .alert]} 5000
    set _ "\"$title. $body\", and OK puts it away"
}
feature hud.no-gps {
    # The boat sends nothing any more.
    need "the readout says it" {[lsearch -glob [drive::names] "No position*"] >= 0} 90000
    wait 2000
    set _ "\"[string map {\n { }} [$::hud::fix.value cget -text]]\""
}
feature boat.numbers {
    need "the numbers show their age" {[lsearch -glob [drive::names] "Speed*old"] >= 0} 15000
    set _ "[lsearch -inline -glob [drive::names] "Speed*old"], [lsearch -inline -glob [drive::names] "Depth*old"]"
}
puts "$checks checks, $bad failed"
exit [expr {$bad > 0}]
