# The banner of an alarm, at the top of the chart. It shows what nobody has
# answered, the most urgent first. "OK" answers one of them: the core keeps
# its danger in the list, and the banner comes back when it gets worse.
#
#   alarm::watch COMMAND         reads the alerts, and runs COMMAND when the
#                                banner has another size
#   alarm::place X Y WIDTH ROWS  shows at most ROWS of them with the middle at X,
#                                and gives the height
#
# An alarm sounds (alarm/sound.tcl). A warning and a notice do not.

namespace eval alarm {
    variable changed ""
    # {ID SEVERITY TITLE BODY} of each alert with no answer
    variable open {}
    variable told {}
    variable shown ""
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

proc alarm::OK {id} { ::lookout::alert ack $id }

proc alarm::place {x y width rows} {
    variable open
    variable shown
    if {$open eq ""} { destroy .alert; set shown ""; return 0 }
    # A new banner only when it says something else: the finger can be on it.
    set want [list $open $rows [siren::works]]
    if {$want ne $shown || ![winfo exists .alert]} { Make $rows; set shown $want }
    foreach row [winfo children .alert] {
        if {[winfo exists $row.title]} { foreach part {title body} { $row.$part configure -wraplength [expr {$width - 180}] } }
    }
    ::place .alert -x $x -y $y -anchor n -width $width
    if {[winfo exists .alert.more]} { .alert.more configure -wraplength [expr {$width - 72}] }
    raise .alert
    update idletasks
    winfo reqheight .alert
}

proc alarm::Make {rows} {
    variable open
    destroy .alert
    frame .alert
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
        grid $row.title -row 0 -column 1 -sticky sw
        if {$body ne ""} { grid $row.body -row 1 -column 1 -sticky nw }
        grid $row.ok -row 0 -column 2 -rowspan 2 -padx {8 15}
        grid columnconfigure $row 1 -weight 1
        pack $row -fill x -pady [expr {$n == 1 ? {12 12} : {0 12}}]
    }
    set more {}
    if {[llength $open] > $rows} { lappend more "[expr {[llength $open] - $rows}] more" }
    if {$bad && ![siren::works]} { lappend more "This computer makes no sound." }
    if {$more ne ""} {
        label .alert.more -text [join $more "  ·  "] -anchor w -justify left
        ztk::class .alert.more add alertbody {*}$ink
        pack .alert.more -fill x -padx {53 15} -pady {0 12}
    }
}
