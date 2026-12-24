# The numbers of the boat: speed, course, and depth.
#
#   hud::numbers FRAME        makes them in FRAME, as .speed .course .depth
#
# A number that the boat sent some time ago has a clock with its age, thin
# digits, and a line below it, so nobody takes it for a new one. After `gone`
# seconds it is dashes. None of the signs needs a color.
#
#   hud::small                what the line at the foot of a small window shows:
#                             "numbers", "beside", "both", or "link"
#   hud::arrange SMALL        puts the numbers and the position in that form, or
#                             in the large one for ""
#
# The line has no names and no position. A lost position takes the place of the
# speed and the course, so nothing moves.

namespace eval hud {
    variable gone 120
    variable numbers ""
    variable ages ""
    # The state of each number in the core, and what a narrow window shows now
    variable states {speed none course none depth none}
    variable arranged ""
    # NAME, the path in the core, the factor, the format, and the unit
    variable paths {
        speed Speed navigation.speedOverGround 1.9438445 %.1f kn
        course Course navigation.courseOverGroundTrue 1 course ""
        depth Depth environment.depth.belowTransducer 1 %.1f m
    }
}

proc hud::numbers {w} {
    variable numbers $w
    variable paths
    foreach {id name path factor format unit} $paths {
        set f $w.$id
        frame $f
        label $f.name -text $name
        label $f.age -image icon-clock -compound left
        label $f.value -text "– –"
        label $f.unit
        frame $f.dash -height 2
        foreach {part class} {name name age age value big unit unit dash dash} { ztk::class $f.$part add $class }
        ztk::class $f add clear
        grid $f.name -row 0 -column 0 -columnspan 2 -sticky w
        grid $f.value $f.unit -row 1 -sticky sw
        grid configure $f.unit -padx {3 0} -pady {0 6}
        grid columnconfigure $f 2 -weight 1
        # The room of the widest number, so the next one stays in its place.
        frame $f.room -height 1
        ztk::class $f.room add clear
        grid $f.room -row 2 -column 0 -columnspan 3 -sticky w
        ztk::accessible $f.value -name $name
        foreach p [list $f {*}[winfo children $f]] { bindtags $p [linsert [bindtags $p] 1 HudNumber] }
    }
    app::on $w <<LookoutBoat>> hud::Numbers
    app::on $w <<LookoutMariner>> hud::Numbers
    Numbers
}

proc hud::Numbers {} {
    variable numbers
    variable paths
    variable gone
    variable ages
    after cancel $ages
    set values [::lookout::boat value {*}[lmap {id name path factor format unit} $paths { set path }]]
    set feet [expr {[::lookout::mariner get depth-unit] eq "feet"}]
    set next 0
    foreach v $values {id name path factor format unit} $paths {
        if {$id eq "depth" && $feet} { set factor [expr {1 / 0.3048}]; set unit ft }
        set text "– –"
        set age ""
        set state [dict get $v state]
        dict set ::hud::states $id $state
        if {$state ne "none"} {
            set seconds [expr {int([dict get $v age])}]
            if {$state eq "lost"} {
                set age [Age $seconds]
                # A new text is due when the age in words changes.
                set due [expr {$seconds < 60 ? 5 - $seconds % 5 : 60 - $seconds % 60}]
                if {!$next || $due < $next} { set next $due }
            }
            if {$state eq "live" || $seconds < $gone} {
                set n [expr {[dict get $v value] * $factor}]
                set text [expr {$format eq "course" ? "[format %03d [expr {round($n) % 360}]]°" : [format $format $n]}]
            }
        }
        Number $numbers.$id $name $text $unit $age
    }
    if {$next} { set ages [after [expr {$next * 1000}] hud::Numbers] }
    Arranged
}

bind HudNumber <ButtonRelease-1> screen::turn

proc hud::small {} {
    variable states
    variable fixed
    if {$fixed eq "live"} { return numbers }
    if {"live" in [list [dict get $states speed] [dict get $states course]]} { return both }
    if {$fixed eq "lost" || [dict get $states depth] ne "none"} { return beside }
    return link
}

# Another form needs another height, so the screen lays out its parts again.
proc hud::Arranged {} {
    variable arranged
    if {$arranged ne "" && $arranged ne [small]} screen::layout
}

proc hud::arrange {form} {
    variable numbers
    variable arranged $form
    set n $numbers
    set all {speed course depth}
    set little [expr {$form ne ""}]
    foreach x $all {
        ztk::class $n.$x.value [expr {$little ? "add" : "remove"}] little
        grid configure $n.$x.unit -pady [list 0 [expr {$little ? 4 : 6}]]
        if {$little} { grid forget $n.$x.name $n.$x.room } else {
            grid $n.$x.name -row 0 -column 0 -columnspan 2 -sticky w
            grid $n.$x.room -row 2 -column 0 -columnspan 3 -sticky w
        }
    }
    switch $form {
        numbers { grid forget $n.fix }
        beside { grid forget $n.speed $n.course; grid configure $n.fix -row 1 -columnspan 2 }
        link { grid forget $n.speed $n.course $n.depth }
    }
    # The age has another place in each form.
    Numbers
}

proc hud::Age {seconds} {
    if {$seconds < 60} { return "[expr {$seconds / 5 * 5}] s" }
    if {$seconds < 3600} { return "[expr {$seconds / 60}] min" }
    return "[expr {$seconds / 3600}] h"
}

# A still number draws nothing: each widget gets only what is new.
proc hud::Number {f name text unit age} {
    set known [expr {$text ne "– –"}]
    Set $f.value -text $text
    # In the line, the age takes the place of the unit.
    set line [expr {$::hud::arranged ne "" && $age ne ""}]
    Set $f.unit -text [expr {$line ? $age : $known ? $unit : ""}]
    Set $f.unit -image [expr {$line ? "icon-clock" : ""}]
    Set $f.unit -compound [expr {$line ? "left" : "none"}]
    if {$age eq ""} {
        ztk::class $f.value remove old
        place forget $f.age
        place forget $f.dash
    } else {
        Set $f.age -text $age
        ztk::class $f.value add old
        if {$line} { place forget $f.age } else { place $f.age -in $f.name -relx 1 -x 8 -rely .5 -anchor w }
        if {$known} { place $f.dash -in $f.value -relx 0 -rely 1 -y -2 -relwidth 1 -height 2 } else { place forget $f.dash }
    }
    set say "$name [expr {$known ? "$text $unit" : {not known}}]"
    if {$age ne ""} { append say ", $age old" }
    if {[dict get [ztk::accessible $f.value] -name] ne $say} { ztk::accessible $f.value -name $say }
}

proc hud::Set {w option value} {
    if {[$w cget $option] ne $value} { $w configure $option $value }
}
