# A ring around the boat, at a distance that the person chooses.
package require lookout

# The part that always runs: the ring on the chart
lookout::work {
    lookout::line ring -color boat -dash 1
    lookout::watch navigation.position draw
    lookout::settings-watch draw
    draw
}

proc draw {} {
    lassign [lookout::place] lat lon
    # An old position is no place for a ring.
    if {$lat eq ""} { ring hide; return }
    # One minute of latitude is one nautical mile.
    set far [expr {[lookout::setting miles] / 60.0}]
    set turn [expr {acos(-1) / 180}]
    set points {}
    for {set a 0} {$a <= 360} {incr a 5} {
        lappend points [expr {$lat + $far * cos($a * $turn)}] \
            [expr {$lon + $far * sin($a * $turn) / cos($lat * $turn)}]
    }
    ring show $points
}

# The panel, while it is open
lookout::panel {
    label .words -textvariable words
    pack .words -pady 40
    lookout::watch navigation.speedOverGround say
    lookout::settings-watch say
    say
}

proc say {} {
    set speed [lookout::value navigation.speedOverGround]
    if {[lookout::health-of navigation.speedOverGround] ne "good" || $speed < 0.1} {
        set ::words "The boat does not move."
    } else {
        set ::words "The ring is [format %.0f [expr {[lookout::setting miles] * 1852 / $speed / 60}]] minutes away."
    }
}
