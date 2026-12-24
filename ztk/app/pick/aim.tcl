# The thing under the cross. A finger moves the chart until the thing is there,
# the card of the cross says what it is, and a press on the card opens the
# report. So no finger covers the thing, and the target is always large.
#
#   aim::look AT X Y   the cross stands still at the place AT, {lon lat}, which is
#                      the point X Y of the chart. With no AT there is no cross
#   aim::open          opens the report of what the card names
#   aim::shows         1 while that report is there. The next drag closes it
#
# The report has the same objects as one of a tap. The card has room for one, so
# it takes a danger first, then a mark with a name, then what the core has first.
# The cross stays for these. For the depth of open water it does not.

namespace eval aim {
    # An answer for an older place is late.
    variable turn 0
    variable next ""
    variable at {}
    variable point {}
    # What the card names: the ID of a vessel or another symbol, or the objects
    variable symbol ""
    variable things {}
    # The turn of the report that the card opened
    variable mine -1
    variable dangers {WRECKS OBSTRN UWTROC}
    variable marks {LIGHTS LITVES LITFLT BOY??? BCN??? DAYMAR TOPMAR LNDMRK MORFAC PILPNT BRIDGE OFSPLF HULKES RTPBCN RADSTA FOGSIG CRANES PYLONS SILTNK}
}

proc aim::look {place {x ""} {y ""}} {
    variable turn
    variable next
    variable at $place
    variable point [list $x $y]
    variable symbol ""
    variable things {}
    incr turn
    after cancel $next
    if {$place ne ""} { Ask $turn 1 }
}

proc aim::Ask {mine first} {
    variable turn
    variable point
    if {$mine == $turn} { ::lookout::pick symbol {*}$point -command [list aim::Symbol $mine $first] }
}

# A vessel moves with no move of the chart, so this asks again each second.
proc aim::Symbol {mine first status value args} {
    variable turn
    variable next
    variable symbol
    variable things
    variable at
    if {$mine != $turn} return
    set next [after 1000 [list aim::Ask $mine 0]]
    if {$status eq "ok" && $value ne ""} {
        set symbol [dict get $value id]
        set thing [pick::Thing $value]
        set rows [lmap r [lrange [dict get $thing rows] 0 1] { string cat [dict get $r label] " " [dict get $r value] }]
        hud::named [dict get $thing title] [join $rows ", "] 1
        return
    }
    if {!$first && $symbol eq ""} return
    set symbol ""
    ::lookout::pick at {*}$at -command [list aim::Objects $mine]
}

proc aim::Objects {mine status value args} {
    variable turn
    variable symbol
    variable things
    if {$mine != $turn || $symbol ne ""} return
    set things {}
    if {$status ne "ok"} { hud::named "" "" 0; return }
    lassign [Choose $value] n name about hold
    if {$n >= 0} { set things [linsert [lreplace $value $n $n] 0 [lindex $value $n]] } else { set things $value }
    hud::named $name $about $hold
}

# The number of the object that the card names, its two lines, and 1 when the
# cross stays for it.
proc aim::Choose {list} {
    variable dangers
    variable marks
    set danger -1
    set mark -1
    set named -1
    set light ""
    set water ""
    set n -1
    foreach thing $list {
        incr n
        set class [dict getdef $thing class ""]
        set title [dict get $thing title]
        if {$class eq "LIGHTS" && $light eq ""} { set light $title }
        if {$class eq "DEPARE" && $water eq "" && ![string match -* $title]} { set water $title }
        if {$class in $dangers} { if {$danger < 0} { set danger $n } } elseif {[Is $class $marks]} {
            if {$mark < 0} { set mark $n }
            # An object with no name has its kind as the title.
            if {$named < 0 && $class ne "LIGHTS" && $title ne [dict getdef $thing chip $title]} { set named $n }
        }
    }
    if {$named >= 0} { set mark $named }
    if {$danger >= 0} {
        set thing [lindex $list $danger]
        set about [dict getdef $thing subtitle ""]
        if {$mark >= 0} { set about "[expr {$about eq "" ? "" : "$about, "}]and [dict get [lindex $list $mark] title]" }
        return [list $danger [dict get $thing title] $about 1]
    }
    if {$mark >= 0} {
        set thing [lindex $list $mark]
        set title [dict get $thing title]
        return [list $mark $title [expr {$light in [list "" $title] ? [dict getdef $thing subtitle ""] : $light}] 1]
    }
    list -1 [expr {$water eq "" ? "" : "$water deep"}] "" 0
}

proc aim::Is {class patterns} {
    foreach p $patterns { if {[string match $p $class]} { return 1 } }
    return 0
}

proc aim::open {} {
    variable at
    variable point
    variable symbol
    variable things
    variable mine
    if {$at eq ""} return
    if {$symbol ne ""} { pick::object $symbol {*}$point } elseif {[llength $things]} { pick::these $things {*}$at {*}$point } else { pick::ask {*}$point }
    set mine $::pick::turn
}

proc aim::shows {} {
    variable mine
    expr {[pick::shown] && $::pick::turn == $mine}
}
