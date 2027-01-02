# The numbers of the boat in the bar at the foot: speed, depth, wind, and more. A
# person chooses them (app/hud/change.tcl).
#
#   hud::numbers FRAME        makes them in FRAME, as .speed .depth ...
#   hud::shows MOST           the ids to show, at most MOST when nobody chose
#   hud::chosen ?IDS?         what a person chose, or "" for the choice of the app
#   hud::marks                the words of the choice that are about parts with one place
#   hud::fixes                0 when a person took the position out of the bar
#   hud::title ID             the name of a number
#
# The buttons for the zoom are one of them, with the id `zoom`. A person who takes
# them out has none.
#
# With no choice the bar has what the boat sends, in the order of `order`, as many as
# it has room for, and no number before the first one comes. A choice is shown whole, in more lines when it needs them.
#
# A number that the boat sent some time ago has a clock with its age, thin
# digits, and a line below it, so nobody takes it for a new one. After `gone`
# seconds it is dashes. None of the signs needs a color.

namespace eval hud {
    variable gone 120
    variable numbers ""
    variable ages ""
    # The state of each number in the core
    variable states {}
    # What the bar shows now
    variable cells {}
    # ID {NAME PATH FACTOR FORMAT UNIT ?PATH OF THE DIRECTION?}
    variable data {
        speed {Speed navigation.speedOverGround 1.9438445 %.1f kn}
        depth {Depth environment.depth.belowTransducer 1 %.1f m}
        wind {Wind environment.wind.speedTrue 1.9438445 %.0f kn environment.wind.directionTrue}
        apparent {"App. wind" environment.wind.speedApparent 1.9438445 %.0f kn environment.wind.angleApparent}
        course {Course navigation.courseOverGroundTrue 1 course ""}
        heading {Heading navigation.headingTrue 1 course ""}
        water {"Water speed" navigation.speedThroughWater 1.9438445 %.1f kn}
        warmth {"Water temp." environment.water.temperature 1 warmth °C}
    }
    # Where a short name says too little: for a screen reader, and in the choice
    variable long {fix "Position" chart "Chart" scale "Scale of the chart" ships "AIS" speed "Speed over ground" wind "True wind" apparent "Apparent wind" course "Course over ground" heading "Heading" depth "Depth" goto "Go to a place" boat "The way back to the boat" north "North" zoom "Zoom buttons" light "Day and night" water "Speed through the water" warmth "Water temperature"}
    # The name while an age stands beside it in a narrow cell
    variable tighter {apparent App. heading Hdg water Water warmth Temp.}
    variable order {speed depth wind apparent course heading water warmth zoom light}
    # These have no place of their own among the numbers, but a person can put them there.
    variable moves {goto boat north}
    # The parts with one place, between the position and the numbers, and in a narrow window
    # in the line above the numbers. Each has its width there, and it is a namespace with
    # `shows`, `form NARROW PAD`, `Fit`, and `Pressed`. Its widget is .bar.ID.
    variable upper {chart {156 choose} scale {116 scales} ships {156 ships}}
    # These have no number: the buttons for the zoom, and the colors for day and night
    variable others {zoom light goto boat north}
    # 1 when the choice of the app has the buttons for the zoom (app/screen.tcl)
    variable zooms 0
    # 1 when the layout has room for the chart (hud/choose.tcl)
    variable charts 0
    # 1 when a small window has no room for the chart, and what else a person chose that waits
    # for a wider window
    variable nochart 0
    variable waits {}
}

proc hud::title {id} { variable long; dict get $long $id }

# The position is no number, and it is in the bar until a person takes it out: the choice
# has the word `nofix` then. "No position" shows all the same (app/screen.tcl).
proc hud::fixes {} { expr {"nofix" ni [marks]} }
# So have the parts of `upper`, such as the ships: `noships` takes them out, and with
# `ships` they show before the first one is heard.
proc hud::marks {} {
    variable upper
    set all [concat nofix [sidewords] {*}[lmap id [dict keys $upper] { list $id no$id }]]
    lmap word [split [::lookout::setup bar] ,] { if {$word ni $all} continue; set word }
}
# Those of them that the bar shows now
proc hud::uppers {} { variable upper; lmap id [dict keys $upper] { if {![upper $id shows]} continue; set id } }
proc hud::upper {id verb args} { variable upper; [lindex [dict get $upper $id] 1]::$verb {*}$args }
proc hud::across {id} {
    variable upper
    # With a raster map the chart has its button too.
    expr {[lindex [dict get $upper $id] 0] * min(1.25, $::letters::now) + ($id eq "chart" && ([choose::maps] || [hud::pictures] ne "") ? 44 : 0)}
}

proc hud::chosen {args} {
    variable order
    variable moves
    if {[llength $args]} { ::lookout::setup bar [join [lindex $args 0] ,]; set ::screen::form ""; screen::layout }
    # A newer app can have written a number that this one does not know. An older one left a
    # button among the numbers that has a side too: the side counts.
    set out {}
    set words [split [::lookout::setup bar] ,]
    foreach id $words { if {($id in $order || $id in $moves) && $id ni $out && "l-$id" ni $words && "r-$id" ni $words} { lappend out $id } }
    return $out
}

proc hud::shows {most} {
    variable order
    variable states
    set mine [chosen]
    if {$mine ne ""} { return $mine }
    variable zooms
    set sent [lmap id $order { if {[dict getdef $states $id none] eq "none"} continue; set id }]
    # One wind is enough for a choice of the app.
    if {"wind" in $sent} { set sent [lmap id $sent { if {$id eq "apparent"} continue; set id }] }
    concat [lrange $sent 0 [expr {max(1, $most) - 1}]] [expr {$zooms ? "zoom" : ""}]
}

# 1 while the bar has no number, and so more room for the position
proc hud::bare {} { variable cells; expr {[Counted $cells] eq ""} }
# The numbers among IDS
proc hud::Counted {ids} { variable others; lmap id $ids { if {$id in $others} continue; set id } }

proc hud::numbers {w} {
    variable numbers $w
    variable data
    variable states {}
    variable cells {}
    dict for {id is} $data {
        set f $w.$id
        Frame $f [lindex $is 0]
        ztk::accessible $f.value -name [title $id]
    }
    zoomcell $w.zoom
    light $w.light
    app::on $w <<LookoutBoat>> hud::Numbers
    app::on $w <<LookoutMariner>> hud::Numbers
    Numbers
}

# One number: its name and its age, the value and its unit, and the line of an old one
proc hud::Frame {f name} {
    frame $f
    label $f.name -text $name
    label $f.age -image icon-clock -compound left
    label $f.value -text "– –"
    label $f.unit
    frame $f.dash -height 2
    foreach {part class} {name name age age value big unit unit dash dash} { ztk::class $f.$part add $class }
    ztk::class $f add clear
    # Over all three columns, so a long name does not push the unit away.
    grid $f.name -row 0 -column 0 -columnspan 3 -sticky w
    grid $f.value $f.unit -row 1 -sticky sw
    grid configure $f.unit -padx {3 0} -pady {0 6}
    grid columnconfigure $f 2 -weight 1
    ztk::accessible $f.value -name $name
}

# Day, dusk, or night, and a press goes to the next one.
proc hud::light {w} {
    frame $w
    ztk::class $w add clear
    label $w.name -text Colors
    label $w.value -compound left -padx 6 -takefocus 1
    foreach {part class} {name name value place} { ztk::class $w.$part add $class; pack $w.$part -anchor w -pady [expr {$part eq "value" ? {3 0} : 0}] }
    ztk::class $w.value add words
    foreach p [list $w $w.name $w.value] { bindtags $p [linsert [bindtags $p] 1 HudLight]; $p configure -cursor hand2 }
    app::on $w <<LookoutMariner>> [list hud::Light $w]
    Light $w
}
bind HudLight <ButtonRelease-1> { if {[page::Inside %W %x %y] && [change::free]} commands::Scheme }
bind HudLight <Key-space> { if {[change::free]} commands::Scheme }
bind HudLight <Key-Return> { if {[change::free]} commands::Scheme }

proc hud::Light {w} {
    set now [::lookout::mariner get scheme]
    if {$now ni {day dusk night}} { set now day }
    $w.value configure -text [string totitle $now] -image icon-$now
    ztk::accessible $w.value -role button -name "Colors: $now"
}

proc hud::Numbers {} {
    variable numbers
    variable data
    variable gone
    variable ages
    variable states
    set all {}
    after cancel $ages
    set paths [concat {*}[lmap {id is} $data { lmap p [list [lindex $is 1] [lindex $is 5]] { if {$p eq ""} continue; set p } }]]
    set got {}
    foreach p $paths v [::lookout::boat value {*}$paths] { dict set got $p $v }
    set feet [expr {[::lookout::mariner get depth-unit] eq "feet"}]
    set was [shows 9]
    set next 0
    dict for {id is} $data {
        lassign $is name path factor format unit side
        if {$id eq "depth" && $feet} { set factor [expr {1 / 0.3048}]; set unit ft }
        set v [dict get $got $path]
        set text "– –"
        set age ""
        set from ""
        set state [dict get $v state]
        dict set states $id $state
        # A source can have no value now, as a sounder that lost the bottom: it has
        # no age then either.
        if {[dict exists $v value]} {
            set seconds [expr {int([dict get $v age])}]
            if {$state eq "lost"} {
                set age [Age $seconds]
                # A new text is due when the age in words changes.
                set due [expr {$seconds < 60 ? 5 - $seconds % 5 : 60 - $seconds % 60}]
                if {!$next || $due < $next} { set next $due }
            }
            if {$state eq "live" || $seconds < $gone} {
                set text [Written $format [expr {[dict get $v value] * $factor}]]
                # The age of the cell is that of the speed, so an old direction is not there.
                if {$side ne "" && [dict get $got $side state] eq "live" && [dict exists [dict get $got $side] value]} { set from [Side $id [dict get $got $side value]] }
            }
        }
        lappend all $numbers.$id [title $id] $text $unit $age $from
    }
    foreach {f name text unit age from} $all { Number $f $name $text $unit $age $from }
    if {$next} { set ages [after [expr {$next * 1000}] hud::Numbers] }
    # The boat sends something new, so the bar can have other numbers.
    if {[shows 9] ne $was} { set ::screen::form ""; screen::layout }
}

proc hud::Written {format n} {
    switch $format {
        course { return "[format %03d [expr {round($n) % 360}]]°" }
        warmth { return [format %.0f [expr {$n - 273.15}]] }
    }
    # From 100 up a decimal says nothing, and takes the room of the unit.
    format [expr {$n >= 99.95 ? "%.0f" : $format}] $n
}

# Where the wind comes from: "240°", or for the apparent wind "38° port", its angle from
# the bow to port or starboard.
proc hud::Side {id n} {
    if {$id ne "apparent"} { return "[format %03d [expr {round($n) % 360}]]°" }
    set n [expr {round($n) % 360}]
    expr {$n > 180 ? "[expr {360 - $n}]° port" : "$n° stb"}
}

proc hud::Age {seconds} {
    if {$seconds < 60} { return "[expr {$seconds / 5 * 5}] s" }
    if {$seconds < 3600} { return "[expr {$seconds / 60}] min" }
    return "[expr {$seconds / 3600}] h"
}

# A still number draws nothing: each widget gets only what is new.
proc hud::Number {f name text unit age from} {
    variable words
    set known [expr {$text ne "– –"}]
    Set $f.value -text $text
    set words($f) [expr {$known ? [list $unit [string trim "$unit $from"]] : {{} {}}}]
    if {$age eq ""} {
        app::class $f.value remove old
        place forget $f.age
        place forget $f.dash
    } else {
        Set $f.age -text $age
        app::class $f.value add old
        place $f.age -in $f.name -relx 1 -x 8 -rely .5 -anchor w
        if {$known} { place $f.dash -in $f.value -relx 0 -rely 1 -y -2 -relwidth 1 -height 2 } else { place forget $f.dash }
    }
    Fit $f
    set said "$name [expr {$known ? [string trim "$text [lindex $words($f) 1]"] : {not known}}]"
    if {$age ne ""} { append said ", $age old" }
    if {[dict get [ztk::accessible $f.value] -name] ne $said} { ztk::accessible $f.value -name $said }
}

# What has no room in its cell gets shorter, and nothing is cut: beside an age first the
# name and then the clock, and beside a number the direction of the wind. The age
# itself, the thin digits, and the line below them always stay.
proc hud::Fit {f} {
    variable words
    variable data
    variable tighter
    if {![info exists words($f)]} return
    set id [winfo name $f]
    # A number of a plugin (app/hud/others.tcl) is not one of the boat.
    set name [expr {[dict exists $data $id] ? [lindex [dict get $data $id] 0] : [Called $id]}]
    lassign $words($f) unit whole
    Set $f.name -text $name
    Set $f.unit -text $whole
    set room [winfo width $f]
    # Not on the screen yet: the bar asks again when it has laid out its cells.
    if {$room <= 1} return
    if {[winfo reqwidth $f.value] + 3 + [winfo reqwidth $f.unit] > $room} { Set $f.unit -text $unit }
    if {[winfo manager $f.age] eq ""} return
    set tight { expr {[winfo reqwidth $f.name] + $gap + [winfo reqwidth $f.age] >= $room} }
    set gap 8
    Set $f.age -image icon-clock
    if {[eval $tight]} { Set $f.name -text [dict getdef $tighter $id $name] }
    if {[eval $tight]} { Set $f.age -image "" }
    if {[eval $tight]} { set gap 4 }
    if {[eval $tight] && $id eq "course"} { Set $f.name -text Crs }
    # Such as "Speed 59 min" on the smallest phones
    foreach less {2 0} { if {[eval $tight]} { set gap $less } }
    if {[dict get [place info $f.age] -x] != $gap} { place configure $f.age -x $gap }
}

proc hud::Set {w option value} {
    if {[$w cget $option] ne $value} { $w configure $option $value }
}
