# The banner of an alarm, at the top of the chart. It shows what nobody has
# answered, the most urgent first. "OK" answers one of them: the core keeps
# its danger in the list, and the banner comes back when it gets worse.
#
# It never hides what it warns about. It stands at the foot while the vessel of its
# first alarm, or the boat, is under its place at the top. It moves only for that,
# and never under a finger.
#
#   alarm::watch COMMAND         reads the alerts, and runs COMMAND when the
#                                banner has another size
#   alarm::place X Y WIDTH ROWS FOOT  shows at most ROWS of them with the middle at
#                                X, below Y or above FOOT, and gives the height that
#                                it takes at the top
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
    variable turn 0
    variable next ""
    # The timer while OK answers nothing
    variable moved ""
    # The room around the vessel and the boat that stays free, in points
    variable free 28
}

proc alarm::watch {command} {
    variable changed $command
    variable open {}
    variable told {}
    variable shown ""
    app::on . <<LookoutAlerts>> alarm::Read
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
        return [list "$who passes very close" "It comes inside your safe distance."]
    }
    if {$title eq "AIS CPA alarm" && [regexp {^(.+) is inside your CPA limit and sends no course$} $body -> who]} {
        if {[string is digit $who]} {
            set kind [table::Kind $who]
            return [list [expr {$kind eq "Ship" ? "A ship is very close" : "$kind, very close"}] "[table::Called $who] is inside your safe distance and does not send its course."]
        }
        return [list "$who is very close" "It is inside your safe distance and does not send its course."]
    }
    if {$title eq "AtoN off position" && [regexp {^(.+) reports itself off position$} $body -> who]} {
        return [list "A buoy is not in its place" $who]
    }
    if {$title eq "" } { return [list $body ""] }
    list $title $body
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
    foreach row [winfo children .alert] { if {[winfo exists $row.title]} { Row $row [expr {$width - 176}] } }
    if {[winfo exists .alert.more]} { .alert.more configure -wraplength [expr {$width - 72}] }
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
    foreach part [winfo children .alert] {
        pack $part -fill x -side [expr {$side eq "top" ? "top" : "bottom"}] -pady 4 -padx [expr {$part eq ".alert.more" ? {53 15} : 0}]
    }
    ::place .alert -x $x -y [expr {$side eq "top" ? $y : $foot}] -anchor [expr {$side eq "top" ? "n" : "s"}] -width $width
}

# The second sentence stands in the line of the first one when there is room. On a
# phone it goes below OK too, so the banner is less high.
proc alarm::Row {row room} {
    if {![winfo exists $row.body]} { $row.title configure -wraplength $room; return }
    foreach part {title body} { $row.$part configure -wraplength 0 }
    if {[winfo reqwidth $row.title] + [winfo reqwidth $row.body] + 12 <= $room} {
        grid $row.body -row 0 -column 2 -rowspan 1 -columnspan 1 -sticky w -padx {12 0}
    } else {
        set phone [expr {$room < 300}]
        $row.title configure -wraplength $room
        $row.body configure -wraplength [expr {$phone ? $room + 98 : $room}]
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
    after cancel $next
    set next ""
    if {$open eq ""} return
    set next [after 1000 alarm::Look]
    ::lookout::alert place [lindex $open 0 0] -command [list alarm::Stands [incr turn]]
}

proc alarm::Stands {mine result data} {
    variable turn
    variable side
    variable quiet
    variable changed
    variable places
    variable fresh
    if {$mine != $turn || $result ne "ok" || ![winfo exists .alert]} return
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

# What a banner at this place would hide: 2 for the vessel and 1 for the boat
proc alarm::Hides {box data} {
    variable free
    lassign $box x0 y0 x1 y1
    set n 0
    foreach {key weight} {vessel 2 boat 1} {
        if {![dict exists $data $key]} continue
        lassign [dict get $data $key] x y
        if {$x > $x0 - $free && $x < $x1 + $free && $y > $y0 - $free && $y < $y1 + $free} { incr n $weight }
    }
    return $n
}

# A mouse that lies still for five looks was left there, and holds nothing.
proc alarm::Held {} {
    variable rests
    set at [winfo pointerxy .]
    if {$at ne [lindex $rests 0]} { set rests [list $at 0] } else { lset rests 1 [expr {[lindex $rests 1] + 1}] }
    expr {[string match .alert* [winfo containing {*}$at]] && [lindex $rests 1] < 5}
}

proc alarm::Make {rows} {
    variable open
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
        label $row.body -text $body -justify left -anchor w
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
    set more {}
    if {[llength $open] > $rows} { lappend more "[expr {[llength $open] - $rows}] more" }
    if {$bad && ![siren::works]} { lappend more "This computer makes no sound." }
    if {$more ne ""} {
        label .alert.more -text [join $more "  ·  "] -anchor w -justify left
        ztk::class .alert.more add alertbody {*}$ink
    }
}
