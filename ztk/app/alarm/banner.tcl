# The banner of an alarm, at the top of the chart. It shows what nobody has
# answered, the most urgent first. "OK" answers one of them: the core keeps
# its danger in the list, and the banner comes back when it gets worse.
#
# It never hides what it warns about. It stands at the foot while the vessel of an
# alarm that it shows, or the boat, is under its place at the top. It moves only for
# that, and never under a finger.
#
#   alarm::watch COMMAND         reads the alerts, and runs COMMAND when the
#                                banner has another size
#   alarm::place X Y WIDTH ROWS FOOT  shows at most ROWS of them with the middle at
#                                X, below Y or above FOOT, and gives the height that
#                                it takes at the top
#
# It says where the vessel is, as seen from the boat: "0.3 nm, ahead to port".
#
# An alarm sounds (alarm/sound.tcl). A warning and a notice do not.

namespace eval alarm {
    variable changed ""
    # {ID SEVERITY TITLE BODY} of each alert with no answer
    variable open {}
    variable told {}
    variable shown ""
    # top or foot, and the two places as {X0 Y0 X1 Y1}
    variable side top
    variable places {top {} foot {}}
    # The looks in a row with no finger and no pointer on it
    variable quiet 0
    # Where the pointer is, and for how many looks
    variable rests {{} 0}
    # True until the banner that just came has its place
    variable fresh 1
    # The number of the last look, the alarms with no answer yet, and the places
    variable turn 0
    variable waits 0
    variable seen {}
    # True while a finger is on the glass
    variable finger 0
    variable next ""
    # The timer while OK answers nothing
    variable moved ""
    # The words for the place of the vessel of each alert, by the id of the alert
    variable wheres {}
    # The alerts whose place a screen reader has said
    variable said {}
    # The room around the vessel and the boat that stays free, in points
    variable free 28
}

proc alarm::watch {command} {
    variable changed $command
    variable open {}
    variable told {}
    variable said {}
    variable shown ""
    app::on . <<LookoutAlerts>> alarm::Read
    bind all <<TouchBegan>> {+set ::alarm::finger 1}
    bind all <<TouchEnded>> {+set ::alarm::finger 0}
    Read
}

proc alarm::Read {} {
    variable open
    variable told
    variable changed
    set new {}
    foreach a [::lookout::alert list] {
        if {[dict get $a acknowledged]} continue
        lappend new [list [dict get $a id] [dict get $a severity] {*}[Words [dict get $a title] [dict get $a body]]]
    }
    set before [siren::works]
    siren::sound [expr {[lsearch -exact -index 1 $new alarm] >= 0}]
    if {$new eq $open && $before == [siren::works]} return
    Moved $open $new
    set open $new
    # A screen reader says each one a single time.
    foreach a $open {
        lassign $a id severity title body
        if {$id in $told} continue
        lappend told $id
        ztk::announce "$title. $body" -politeness assertive
    }
    {*}$changed
}

# The words of a plugin say "AIS CPA alarm" and "AtoN off position". These say
# the same to a person who does not know the letters. Other words stay.
proc alarm::Words {title body} {
    if {$title eq "AIS CPA alarm" && [regexp {^(.+) is closing inside your CPA limit$} $body -> who]} {
        if {[string is digit $who]} {
            set kind [table::Kind $who]
            return [list [expr {$kind eq "Ship" ? "A ship passes very close" : "$kind, very close"}] "[table::Called $who] comes inside your safe distance."]
        }
        return [list [expr {[table::Distress $who] ? "$who, very close" : "$who passes very close"}] "It comes inside your safe distance."]
    }
    if {$title eq "AIS CPA alarm" && [regexp {^(.+) is inside your CPA limit and sends no course$} $body -> who]} {
        if {[string is digit $who]} {
            set kind [table::Kind $who]
            return [list [expr {$kind eq "Ship" ? "A ship is very close" : "$kind, very close"}] "[table::Called $who] is inside your safe distance and does not send its course."]
        }
        return [list [expr {[table::Distress $who] ? "$who, very close" : "$who is very close"}] "It is inside your safe distance and does not send its course."]
    }
    if {$title eq "AtoN off position" && [regexp {^(.+) reports itself off position$} $body -> who]} {
        return [list "A buoy is not in its place" $who]
    }
    if {$title eq "" } { return [list $body ""] }
    list $title $body
}

# "0.3 nm, ahead to port", or "" when nobody knows. With no direction of the bow it
# says "0.3 nm to the northwest". A report of AGE seconds that is a minute old or more
# says so: "0.3 nm, ahead, 2 min ago".
proc alarm::Where {lon lat {age 0}} {
    set boat [::lookout::boat position]
    if {[dict get $boat state] ne "live"} { return "" }
    lassign [hud::Range [dict get $boat lon] [dict get $boat lat] $lon $lat] meters degrees
    set miles [expr {$meters / 1852.0}]
    set far [expr {$miles < 0.1 ? "Under 0.1 nm" : "[format %.1f $miles] nm"}]
    set old [expr {$age < 60 ? "" : ", [expr {int($age / 60)}] min ago"}]
    # So near, the errors of both places are larger than the way between them.
    if {$meters < 30} { return $far$old }
    set bow [Bow]
    if {$bow eq ""} {
        set names {north northeast east southeast south southwest west northwest}
        return "$far to the [lindex $names [expr {round($degrees / 45) % 8}]]$old"
    }
    set sides {ahead "ahead to starboard" "to starboard" "astern to starboard" astern "astern to port" "to port" "ahead to port"}
    return "$far, [lindex $sides [expr {round(($degrees - $bow) / 45) % 8}]]$old"
}

# The direction of the bow, or "". The course over the ground says it from one knot on,
# as for the sign of the boat (plugins/ownship/bow.zig).
proc alarm::Bow {} {
    lassign [::lookout::boat value navigation.headingTrue navigation.courseOverGroundTrue navigation.speedOverGround] heading course speed
    if {[dict get $heading state] eq "live"} { return [dict get $heading value] }
    if {[dict get $course state] eq "live" && [dict get $speed state] eq "live" && [dict get $speed value] >= 0.51} { return [dict get $course value] }
    return ""
}

# The second sentence of an alarm with the place of its vessel in it. The first one
# says already that the vessel comes too close.
proc alarm::Placed {body where} {
    if {$where eq "" || ![regexp {^(It|.+ \d+) (?:comes|is) inside your safe distance( and does not send its course)?\.$} $body -> who silent]} { return $body }
    set out "$where."
    if {$who ne "It"} { set out "$who: [string tolower $where 0]." }
    if {$silent ne ""} { append out " It does not send its course." }
    return $out
}

# A row can get another alarm under a finger that is on its way to OK. So for a
# moment after that, OK answers nothing.
proc alarm::OK {id} {
    variable moved
    if {$moved eq ""} { ::lookout::alert ack $id }
}

proc alarm::Moved {before now} {
    variable moved
    foreach a $before b $now {
        if {$a eq "" || $b eq "" || [lindex $a 0] eq [lindex $b 0]} continue
        after cancel $moved
        set moved [after 700 {set ::alarm::moved ""}]
        return
    }
}

proc alarm::place {x y width rows foot} {
    variable open
    variable shown
    variable side
    variable places
    variable fresh
    if {$open eq ""} { destroy .alert; set shown ""; set side top; set fresh 1; return 0 }
    # A new banner only when it says something else: the finger can be on it.
    set want [list $open $rows [siren::works]]
    set new [expr {$want ne $shown || ![winfo exists .alert]}]
    if {$new} { Make $rows; set shown $want }
    set n 0
    foreach a [lrange $open 0 $rows-1] { Row .alert.r[incr n] [expr {$width - 184}] [lindex $a 3] }
    foreach part {.alert.more .alert.mute} { if {[winfo exists $part]} { $part configure -wraplength [expr {$width - 72}] } }
    Put $side $x $y $width $foot
    raise .alert
    update idletasks
    set high [winfo reqheight .alert]
    set left [expr {$x - $width / 2.0}]
    set places [list top [list $left $y [expr {$left + $width}] [expr {$y + $high}]] foot [list $left [expr {$foot - $high}] [expr {$left + $width}] $foot]]
    # A low window has no place at the foot.
    if {$side eq "foot" && $foot - $high < $y} { set side top; Put top $x $y $width $foot }
    update idletasks
    if {$new} Look
    expr {$side eq "top" ? $high : 0}
}

# If it stands at the foot
proc alarm::low {} {
    variable side
    expr {$side eq "foot" && [winfo exists .alert]}
}

# The first alarm stands at the edge that does not move, so a second one never
# pushes its OK away from under a finger.
proc alarm::Put {side x y width foot} {
    set edge [expr {$side eq "top" ? "top" : "bottom"}]
    set parts [lsearch -all -inline [winfo children .alert] .alert.r*]
    set last [lsearch -all -inline [winfo children .alert] .alert.mute]
    set more [lsearch -all -inline [winfo children .alert] .alert.more]
    # That there is no sound stands below all others in both places.
    set parts [expr {$side eq "top" ? [concat $parts $more $last] : [concat $last $parts $more]}]
    if {[winfo manager .alert.r1] eq "" || [dict get [pack info .alert.r1] -side] ne $edge} {
        pack forget {*}$parts
        foreach part $parts { pack $part -fill x -side $edge -pady 4 -padx [expr {$part in {.alert.more .alert.mute} ? {53 15} : 0}] }
    }
    ::place .alert -x $x -y [expr {$side eq "top" ? $y : $foot}] -anchor [expr {$side eq "top" ? "n" : "s"}] -width $width
}

# The second sentence stands in the line of the first one when there is room. On a
# phone it goes below OK too, so the banner is less high. The room is that of its
# longest words, by their letters, so OK stays in its place when the vessel goes around
# the boat.
proc alarm::Row {row room body} {
    if {[winfo exists $row.body]} {
        set now [$row.body cget -text]
        set long [Placed $body "Under 0.1 nm, astern to starboard, 10 min ago"]
        $row.body configure -text [expr {[string length $long] > [string length $body] ? $long : $body}]
        Fit $row $room
        grid rowconfigure $row 1 -minsize [expr {[dict get [grid info $row.body] -row] == 1 ? [winfo reqheight $row.body] : 0}]
        $row.body configure -text $now
    } else { Fit $row $room }
}

proc alarm::Fit {row room} {
    if {![winfo exists $row.body]} { $row.title configure -wraplength $room; return }
    foreach part {title body} { $row.$part configure -wraplength 0 }
    if {[winfo reqwidth $row.title] + [winfo reqwidth $row.body] + 12 <= $room} {
        grid $row.body -row 0 -column 2 -rowspan 1 -columnspan 1 -sticky w -padx {12 0}
    } else {
        set phone [expr {$room < 300}]
        $row.title configure -wraplength $room
        $row.body configure -wraplength [expr {$phone ? $room + 106 : $room}]
        grid $row.body -row 1 -column 1 -columnspan [expr {$phone ? 3 : 2}] -sticky nw -padx 0
        grid $row.ok -rowspan [expr {$phone ? 1 : 2}]
    }
}

# ---- Its place

# Asks each second where the vessel and the boat are.
proc alarm::Look {} {
    variable open
    variable turn
    variable next
    variable waits
    variable seen
    after cancel $next
    set next ""
    if {$open eq "" || ![winfo exists .alert]} return
    set next [after 1000 alarm::Look]
    incr turn
    set seen {}
    set all [lrange $open 0 [llength [lsearch -all [winfo children .alert] .alert.r*]]-1]
    set waits [llength $all]
    foreach a $all { ::lookout::alert place [lindex $a 0] -command [list alarm::Stands $turn [lindex $a 0]] }
}

proc alarm::Stands {mine id result data} {
    variable turn
    variable waits
    variable seen
    variable side
    variable quiet
    variable changed
    variable places
    variable fresh
    if {$mine != $turn || $result ne "ok" || ![winfo exists .alert]} return
    Say $id $data
    lappend seen {*}$data
    if {[incr waits -1] > 0} return
    set data $seen
    if {[Held]} { set quiet 0 } else { incr quiet }
    set first $fresh
    set fresh 0
    set other [expr {$side eq "top" ? "foot" : "top"}]
    if {[Hides [dict get $places $side] $data] <= [Hides [dict get $places $other] $data]} return
    if {[lindex [dict get $places foot] 1] < [lindex [dict get $places top] 1]} return
    if {$quiet < 2 && !$first} return
    set side $other
    {*}$changed
}

# Writes where the vessel of an alarm is now. A screen reader hears it one time.
proc alarm::Say {id data} {
    variable open
    variable wheres
    variable said
    set where [expr {[dict exists $data at] ? [Where {*}[dict get $data at] [expr {[dict exists $data age] ? [dict get $data age] : 0}]] : ""}]
    if {$where eq ""} { dict unset wheres $id } else { dict set wheres $id $where }
    set n [lsearch -exact -index 0 $open $id]
    set label .alert.r[expr {$n + 1}].body
    if {$n < 0 || ![winfo exists $label]} return
    set body [lindex $open $n 3]
    set text [Placed $body $where]
    if {[$label cget -text] ne $text} { $label configure -text $text }
    if {$text eq $body || $id in $said} return
    lappend said $id
    # With two alarms the ear needs the name too. It is in one of the two sentences.
    ztk::announce [expr {[string match "It *" $body] ? "[lindex $open $n 2]. $text" : $text}] -politeness assertive
}

# What a banner at this place would hide: 4 for each vessel and 1 for the boat, which
# each alarm names
proc alarm::Hides {box data} {
    variable free
    lassign $box x0 y0 x1 y1
    set n 0
    foreach {key at} $data {
        if {$key ni {vessel boat}} continue
        lassign $at x y
        if {$x > $x0 - $free && $x < $x1 + $free && $y > $y0 - $free && $y < $y1 + $free} { incr n [expr {$key eq "vessel" ? 4 : 1}] }
    }
    return $n
}

# A mouse that lies still for five looks was left there, and holds nothing. A finger
# holds as long as it is there.
proc alarm::Held {} {
    variable rests
    variable finger
    set at [winfo pointerxy .]
    if {$at ne [lindex $rests 0]} { set rests [list $at 0] } else { lset rests 1 [expr {[lindex $rests 1] + 1}] }
    expr {[string match .alert* [winfo containing {*}$at]] && ($finger || [lindex $rests 1] < 5)}
}

proc alarm::Make {rows} {
    variable open
    variable wheres
    variable said
    foreach id [dict keys $wheres] { if {[lsearch -exact -index 0 $open $id] < 0} { dict unset wheres $id } }
    set said [lmap id $said { if {[lsearch -exact -index 0 $open $id] < 0} continue; set id }]
    destroy .alert
    frame .alert -pady 4
    ztk::class .alert add alert
    # One color for all: that of the most urgent one, which is the first.
    set bad [expr {[lindex $open 0 1] eq "alarm"}]
    set ink [expr {$bad ? {onbad} : {}}]
    if {$bad} { ztk::class .alert add alarm }
    set n 0
    foreach a [lrange $open 0 $rows-1] {
        lassign $a id severity title body
        set row .alert.r[incr n]
        frame $row
        ztk::class $row add clear
        label $row.icon -image icon-[expr {$severity in {warning notice} ? $severity : "alarm"}]
        label $row.title -text $title -justify left -anchor w
        label $row.body -text [Placed $body [expr {[dict exists $wheres $id] ? [dict get $wheres $id] : ""}]] -justify left -anchor w
        button $row.ok -text OK -command [list alarm::OK $id]
        foreach {part class} {icon alerticon title alerttitle body alertbody ok ok} { ztk::class $row.$part add $class {*}$ink }
        # Two of these buttons can show, so each has the title of its alarm.
        ztk::accessible $row.ok -name "OK, $title"
        ztk::accessible $row.icon -name [string totitle $severity]
        grid $row.icon -row 0 -column 0 -rowspan 2 -padx {15 12}
        grid $row.title -row 0 -column 1 -sticky w
        if {$body eq ""} { destroy $row.body }
        grid $row.ok -row 0 -column 3 -rowspan 2 -padx {8 10}
        grid columnconfigure $row 2 -weight 1
    }
    set words {}
    if {[llength $open] > $rows} { lappend words more "[expr {[llength $open] - $rows}] more" }
    if {$bad && ![siren::works]} { lappend words mute "This computer makes no sound." }
    foreach {part text} $words {
        label .alert.$part -text $text -anchor w -justify left
        ztk::class .alert.$part add alertbody {*}$ink
    }
}
