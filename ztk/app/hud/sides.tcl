# The buttons of the bar that a person can move: "Go to", the boat, north, and the zoom.
#
#   hud::sides ?NARROW?  {LEFT RIGHT}: the ids at the left end of the bar, and those at the
#                        right one, before the settings
#   hud::act ID          the widget of one of them, or "" for another part
#   hud::acts            their ids. In a narrow window the zoom is a cell among the numbers
#   hud::put ID SIDE N   to the place N of the side l or r. "" for SIDE takes it out
#   hud::free ID         forgets its side: it goes among the numbers
#   hud::words ?ON?      1 while the buttons have a word below their sign
#   hud::own ID          the width of a part with no number in a wide window, else 0
#
# The setting of the bar has a word for each: `l-north` and `r-boat` in their order, or
# `nonorth`. One that stands between two numbers is a name in the list of the numbers, as
# they are. One with no word stands at the right, and in a narrow window "Go to" at the left.
# The settings have no word: they stand at the right end always, so nobody loses the way
# to them.
#
# North is out of the bar only while north is up. On a turned chart it comes back.
#
# In a small window a zoom at a side waits where the position, the ships, and one number need
# its room (`zoomless`, from app/screen.tcl). Its word stays, so it comes back to its side.

namespace eval hud {
    variable act {goto .bar.goto boat .follow north .compass zoom .bar.numbers.zoom}
    variable zoomless 0
}

proc hud::act {id} { variable act; dict getdef $act $id "" }
proc hud::acts {{narrow ""}} { if {$narrow eq ""} { set narrow $::hud::narrow }; expr {$narrow ? {goto boat north} : {goto boat north zoom}} }
# The words of the setting that this file knows
proc hud::sidewords {} { variable act; concat nowords {*}[lmap id [dict keys $act] { list l-$id r-$id no$id }] }

proc hud::sides {{narrow ""}} {
    if {$narrow eq ""} { set narrow $::hud::narrow }
    set words [split [::lookout::setup bar] ,]
    set left {}
    set right {}
    foreach word $words {
        if {![regexp {^([lr])-([a-z]+)$} $word -> side id] || $id ni [acts $narrow] || $id in [concat $left $right]} continue
        if {$id eq "zoom" && $::hud::zoomless} continue
        if {$side eq "l"} { lappend left $id } else { lappend right $id }
    }
    foreach id {goto boat north} {
        if {$id in [concat $left $right]} continue
        if {"no$id" in $words && ($id ne "north" || ![Turned])} continue
        # A narrow window has no cell for it.
        if {$id in $words && !$narrow} continue
        if {$id eq "goto" && $narrow} { set left [linsert $left 0 $id] } else { lappend right $id }
    }
    list $left $right
}

proc hud::Sided {id words} { lsearch -all -inline -not -regexp $words "^(l-|r-|no)$id\$" }
proc hud::put {id side {n end}} {
    lassign [sides] left right
    foreach v {left right} { set $v [lsearch -all -inline -exact -not [set $v] $id] }
    switch $side { l { set left [linsert $left $n $id] } r { set right [linsert $right $n $id] } }
    set marks [marks]
    # What is at a side only for now keeps its word: north on a turned chart, and in a narrow
    # window a button from between the numbers.
    foreach v {left right} { set $v [lmap x [set $v] { if {$x ne $id && ("no$x" in $marks || $x in [chosen])} continue; set x }] }
    foreach x [concat $left $right $id] { set marks [Sided $x $marks] }
    lappend marks {*}[lmap x $left { set _ l-$x }] {*}[lmap x $right { set _ r-$x }]
    if {$side eq ""} { lappend marks no$id }
    chosen [concat [lsearch -all -inline -exact -not [chosen] $id] $marks]
}
proc hud::free {id} { chosen [concat [chosen] [Sided $id [marks]]] }

proc hud::words {args} {
    if {[llength $args]} {
        set marks [lsearch -all -inline -exact -not [marks] nowords]
        chosen [concat [chosen] $marks [expr {[lindex $args 0] ? "" : "nowords"}]]
    }
    expr {"nowords" ni [marks]}
}

proc hud::own {id} {
    switch $id {
        light { return [expr {int(96 * min(1.25, $::letters::now))}] }
        zoom { return 104 }
        goto - boat - north {
            # A small window has less room at the short words, and enough for a finger. North
            # has room for its word on a turned chart, also when the others have none.
            if {[words] && [winfo width .] >= 1312} { return 68 }
            return [expr {$id eq "north" ? 56 : 46}]
        }
    }
    return 0
}

# How the buttons look in a wide window, or in the line at the foot of a narrow one
proc hud::Acts {} {
    variable narrow
    set say [expr {!$narrow && [words]}]
    foreach {w id word} {.bar.goto goto "Go to" .follow boat Boat .bar.turn "" Settings} {
        set width [expr {$narrow ? 36 : $id ne "" ? [own $id] - 2 : !$say ? 44 : [winfo width .] >= 1312 ? 66 : 62}]
        $w configure -text [expr {$say ? $word : ""}] -compound [expr {$say ? "top" : "none"}] -width $width -height [expr {$narrow ? 36 : 60}]
    }
    .compass configure -width [expr {$narrow ? 36 : [own north] - 2}] -height [expr {$narrow ? 36 : 60}]
    Needle
}
