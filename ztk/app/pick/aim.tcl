# The thing under the cross. A finger moves the chart until the thing is there, the
# line at the top names it while the chart moves, and a press on the line opens
# the report. So no finger covers the thing, and the target is always large.
#
#   aim::look AT X Y   the cross is at the place AT, {lon lat}, which is the point
#                      X Y of the chart. With no AT there is no cross, and with
#                      "pause" the words stay and ask nothing until the next AT
#   aim::goes AT X Y   the chart glides until AT is under the cross. It is at the
#                      point X Y now, and the line names it at once
#   aim::open          opens the report of what the line names
#   aim::on X Y        1 when this point of the chart is on the cross
#   aim::shows         1 while that report is there. The next drag closes it
#
# The report has the same objects as one of a tap. The line has room for one, so
# it takes a danger first, then a mark with a name. With none of them it says the
# water: "Depth 1.8 to 3.6 m". The cross stays for a thing, and not for water.
#
# The words are live and calm at the same time:
#   - The core gets one question at a time, and at most 10 in a second. So the
#     chart never waits for the words.
#   - New words must hold for `settle` ms, and the line changes 4 times in a
#     second at most. A thing that a fast drag only crosses does not show.
#   - A thing stays until the cross is `leave` points past the last place where
#     the core had it.
#   - Words older than `old` ms are wrong words. Then the water of the last
#     answer takes their place.
#   - The words that just went do not come back within `back` ms.

namespace eval aim {
    variable every 300
    variable settle 150
    variable each 250
    variable back 500
    variable leave 12
    variable old 250
    # Points in a second. Above this speed nobody reads the name of a thing.
    variable fast 80

    # An answer with an older turn is late.
    variable turn 0
    variable next ""
    variable at {}
    variable point {}
    # The time of the last move, and the speed then
    variable moved 0
    variable speed 0.0
    # 1 while a question is on its way, and the time and the place of it
    variable asking 0
    variable asked 0
    variable where {}
    # What the line says: {kind KIND key KEY name NAME about ABOUT symbol ID
    # things LIST place AT}, with KIND thing or water, the time since then, and
    # when and where an answer had it last. `past` is the key before it.
    variable now {}
    variable since 0
    # The end of a glide to a place that the line names already
    variable there 0
    # 1 when the next answer needs no wait
    variable sure 0
    variable seen 0
    variable place {}
    variable past ""
    # The words that wait, and since when
    variable new ""
    variable waits 0
    # The turn of the report that the line opened
    variable mine -1
    variable dangers {WRECKS OBSTRN UWTROC}
    variable marks {LIGHTS LITVES LITFLT BOY??? BCN??? DAYMAR TOPMAR LNDMRK MORFAC PILPNT BRIDGE OFSPLF HULKES RTPBCN RADSTA FOGSIG CRANES PYLONS SILTNK}
}

proc aim::Clock {} { clock milliseconds }

proc aim::look {to {x ""} {y ""}} {
    variable turn
    variable next
    variable at
    variable point [list $x $y]
    variable moved
    variable speed
    variable asking
    variable now
    if {$to eq "pause"} {
        incr turn
        after cancel $next
        variable new ""
        set asking 0
        return
    }
    if {$to eq ""} {
        incr turn
        after cancel $next
        variable past ""
        variable new ""
        variable where {}
        variable asked 0
        set asking 0
        variable there 0
        variable sure 0
        set at {}
        set now {}
        hud::named "" "" 0
        return
    }
    set t [Clock]
    if {$at ne ""} {
        set v [expr {[Points $at $to] * 1000.0 / max(1, $t - $moved)}]
        # The steps of a finger are not even.
        set speed [expr {$t - $moved > 200 ? $v : ($speed + $v) / 2}]
    }
    set at $to
    set moved $t
    if {!$asking} Next
}

proc aim::goes {to x y} {
    variable at $to
    variable point
    variable turn
    variable sure 1
    variable there [expr {[Clock] + ([motion::less] ? 0 : $::motion::near)}]
    incr turn
    set was $point
    set point [list $x $y]
    Ask $turn
    if {$was ne {{} {}}} { set point $was }
}

proc aim::Points {a b} {
    set scale [::lookout::chart scale]
    expr {$scale > 0 ? [lindex [hud::Range {*}$a {*}$b] 0] / ($scale * $::hud::point) : 0.0}
}

proc aim::Moves {} {
    variable moved
    expr {[Clock] - $moved < 200}
}

# The next question: soon after a move, or while words wait. A vessel moves with
# no move of the chart, so it asks each second in each case.
proc aim::Next {} {
    variable next
    variable every
    variable asked
    variable at
    variable where
    variable new
    variable turn
    after cancel $next
    variable there
    set wait [expr {$at ne $where || $new ne "" ? $every : 1000}]
    set next [after [expr {max(0, $there - [Clock], min($wait, $wait - ([Clock] - $asked)))}] [list aim::Ask $turn]]
}

proc aim::Ask {mine} {
    variable turn
    variable point
    variable asking
    variable asked
    variable at
    variable where
    if {$mine != $turn} return
    set asking 1
    set asked [Clock]
    set where $at
    ::lookout::pick symbol {*}$point -command [list aim::Symbol $mine]
}

proc aim::Symbol {mine status value args} {
    variable turn
    variable where
    if {$mine != $turn} return
    if {$status eq "ok" && $value ne ""} {
        Answer [list [Vessel $value]] ""
        return
    }
    ::lookout::pick at {*}$where -command [list aim::Objects $mine]
}

proc aim::Vessel {value} {
    set thing [pick::Thing $value]
    set rows [lmap r [lrange [dict get $thing rows] 0 1] { string cat [dict get $r label] " " [dict get $r value] }]
    set id [dict get $value id]
    dict create kind thing key [list symbol $id] name [dict get $thing title] about [join $rows ", "] symbol $id things {}
}

proc aim::Objects {mine status value args} {
    variable turn
    if {$mine != $turn} return
    Answer {*}[Chosen $status $value]
}

# THINGS are the named things of the answer, the most important first. WATER is
# what the line says with none of them.
proc aim::Answer {things water} {
    variable asking 0
    variable where
    variable at
    variable asked
    variable old
    variable leave
    # An answer for a place that the cross left is no answer.
    if {[Clock] - $asked <= $old || [Points $where $at] <= $leave} { Judge $things $water }
    Next
}

# The same as Choose for the answer to a question. One that failed is not a place
# with no chart.
proc aim::Chosen {status value} {
    if {$status eq "ok"} { return [Choose $value] }
    set name "The chart gave no answer"
    list {} [dict create kind water key [list water $name] name $name about "" symbol "" things {}]
}

proc aim::Judge {things water} {
    variable now
    variable where
    variable at
    variable since
    variable seen
    variable place
    variable past
    variable new
    variable waits
    variable settle
    variable each
    variable back
    variable leave
    variable old
    variable speed
    variable fast
    set t [Clock]
    if {$water eq ""} { set water [dict create kind water key "" name "" about "" symbol "" things {}] }
    set best [expr {[llength $things] ? [lindex $things 0] : $water}]
    variable sure
    if {$now eq "" || $sure} { set sure 0; Say $best; return }
    set key [dict get $now key]
    set thing [expr {[dict get $now kind] eq "thing"}]
    # While the chart moves, the thing on the line goes before its neighbor, but
    # not before a danger.
    if {$thing && [Moves] && ![dict getdef $best danger 0]} {
        foreach x $things { if {[dict get $x key] eq $key} { set best $x } }
    }
    if {[dict get $best key] eq $key} {
        set new ""
        set seen $t
        set place $where
        if {[dict get $best name] ne [dict get $now name] || [dict get $best about] ne [dict get $now about]} {
            # The numbers of a vessel
            if {$t - $since >= 1000} { Say $best }
        } else {
            set now $best
            dict set now place $where
        }
        return
    }
    if {$thing && [dict get $best kind] eq "water" && [Points $place $at] <= $leave} { set new ""; return }
    if {[dict get $best key] ne $new} { set new [dict get $best key]; set waits $t }
    if {$t - $since < $each} return
    if {$t - $waits >= $settle && ([dict get $best kind] eq "water" || $speed <= $fast || ![Moves])} {
        set to $best
    } elseif {$t - $seen > $old && [dict get $water key] ne $key} { set to $water } else return
    if {[dict get $to key] eq $past && $t - $since < $back} return
    Say $to
}

proc aim::Say {what} {
    variable now
    variable since
    variable seen
    variable place
    variable where
    variable past
    variable new
    if {$now ne "" && [dict get $now key] ne [dict get $what key]} { set past [dict get $now key] }
    set now $what
    dict set now place $where
    set place $where
    set since [Clock]
    set seen $since
    if {$new eq [dict get $what key]} { set new "" }
    hud::named [dict get $what name] [dict get $what about] [expr {[dict get $what kind] eq "thing"}]
}

# The things of LIST that the line can name, the most important first, and the
# water. Each has all objects for the report, its own one first.
proc aim::Choose {list} {
    variable dangers
    variable marks
    set danger {}
    set named {}
    set other {}
    set light ""
    # The arcs of a light with sectors go far from it. At its own place its beacon
    # or landmark is there too, and a buoy has no sectors.
    set stands 0
    foreach thing $list {
        set class [dict getdef $thing class ""]
        if {[Is $class $marks] && ![Is $class {LIGHTS TOPMAR BOY???}]} { set stands 1 }
    }
    set n -1
    foreach thing $list {
        incr n
        set class [dict getdef $thing class ""]
        set title [dict get $thing title]
        if {$class eq "LIGHTS" && !$stands && [string first SECTR1 [dict getdef $thing raw ""]] >= 0} continue
        if {$class eq "LIGHTS" && $light eq ""} { set light $title }
        if {$class in $dangers} { lappend danger $n } elseif {[Is $class $marks]} {
            # An object with no name has its kind as the title.
            if {$class ne "LIGHTS" && $title ne [dict getdef $thing chip $title]} { lappend named $n } else { lappend other $n }
        }
    }
    set all {}
    foreach n [list {*}$danger {*}$named {*}$other] {
        set thing [lindex $list $n]
        set title [dict get $thing title]
        set about [dict getdef $thing subtitle ""]
        if {$n in $danger} {
            set mark [lindex [list {*}$named {*}$other] 0]
            if {$mark ne ""} { set about "[expr {$about eq "" ? "" : "$about, "}]and [dict get [lindex $list $mark] title]" }
        } elseif {$light ni [list "" $title]} { set about $light }
        # A mark with no name can have a text of the chart, such as "Danger Rock".
        set note [lindex [dict getdef $thing notes ""] 0]
        if {$note ne "" && $n ni $danger && $n ni $named && [dict getdef $thing class ""] ne "LIGHTS" && [string length $note] <= 60} {
            set about [dict getdef $thing chip $title]
            set title [string trimright $note .]
        }
        # "Q W 1s 3m" alone says nothing to a person who does not know the short form.
        if {[dict getdef $thing class ""] eq "LIGHTS"} { set title "Light, $title"; regsub {^Light(,| —) } $about "" about }
        lappend all [dict create kind thing key [list [dict getdef $thing class ""] $title] name $title about $about symbol "" things [linsert [lreplace $list $n $n] 0 $thing] danger [expr {$n in $danger}]]
    }
    set water [Water $list]
    # The report begins with what the line says, and not with a contour beside it.
    foreach class {LNDARE DRGARE DEPARE} {
        set n [lsearch -exact [lmap thing $list { dict getdef $thing class "" }] $class]
        if {$n > 0} { set list [linsert [lreplace $list $n $n] 0 [lindex $list $n]] }
    }
    list $all [dict create kind water key [list water $water] name $water about "" symbol "" things $list]
}

# "Depth 1.8 to 3.6 m", the name of a dredged channel, or "Land"
proc aim::Water {list} {
    set water ""
    set land ""
    foreach thing $list {
        set title [dict get $thing title]
        switch [dict getdef $thing class ""] {
            DEPARE {
                if {[string match -* $title]} { return "Dries at low water" }
                if {[regexp {^([\d.,]+) (\S+?)–([\d.,]+) (\S+)$} $title -> low unit high unit2] && $unit eq $unit2} { return "Depth $low to $high $unit" }
                return "Depth $title"
            }
            DRGARE { if {$water eq ""} { set water $title } }
            LNDARE { set land Land }
        }
    }
    if {$water ne ""} { return $water }
    if {$land ne ""} { return $land }
    expr {[llength $list] ? "No depth here" : [chart::Waits] ? "The chart here still opens" : "No chart here"}
}

proc aim::Is {class patterns} {
    foreach p $patterns { if {[string match $p $class]} { return 1 } }
    return 0
}

proc aim::open {} {
    variable at
    variable point
    variable now
    variable mine
    if {$at eq ""} return
    set ::pick::by_line 1
    if {$now eq "" || ([dict get $now symbol] eq "" && ![llength [dict get $now things]])} { pick::ask {*}$point } elseif {[dict get $now symbol] ne ""} {
        pick::object [dict get $now symbol] {*}$point
    } else { pick::these [dict get $now things] {*}[dict get $now place] {*}$point }
    set ::pick::by_line 0
    set mine $::pick::turn
}

proc aim::on {x y} {
    lassign [hud::Middle] x0 y0
    expr {hypot($x - $x0, $y - $y0) <= 24}
}

proc aim::shows {} {
    variable mine
    expr {[pick::shown] && $::pick::turn == $mine}
}
