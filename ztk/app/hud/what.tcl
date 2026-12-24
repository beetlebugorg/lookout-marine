# The line at the top of the window. It says one thing at a time, and it is away
# with nothing to say:
#
#   hud::what W COMMAND COMMAND2 makes the line. COMMAND opens the report of the
#                                thing under the cross, and COMMAND2 runs when the
#                                line comes or goes
#   hud::named NAME ABOUT HOLD   what lies under the cross. With HOLD the cross
#                                stays for the thing
#   hud::status WHO TEXT ?COMMAND?
#                                what the app does before the first chart is there,
#                                such as "Finding your charts…". A press runs
#                                COMMAND. "" ends the words of WHO
#   hud::says                    1 while the line has words
#
# The words of the cross go before those of the app. The place and the size of
# the line never change, so only the words do. It stands at the top, where the
# hand that moves the chart does not cover it. An alarm and a fault have their
# own place (alarm/banner.tcl, screen::note).

namespace eval hud {
    variable what ""
    variable whats {}
    variable hold 0
    # The words of the cross {NAME ABOUT}, and WHO to {TEXT COMMAND}
    variable name {"" ""}
    variable statuses {}
    variable talks 0
    # Two steps of a start can have a moment between them.
    variable pause 400
}

proc hud::what {w command changed} {
    variable what $w
    variable whats [list $command $changed]
    variable name {"" ""}
    variable statuses {}
    variable talks 0
    after cancel hud::Quiet
    frame $w
    ztk::class $w add card small
    button $w.name -anchor w -justify left -command hud::Press
    ztk::class $w.name add what
    place $w.name -x 0 -y 0 -relwidth 1 -relheight 1
    # The arrow has its own place, so no long name goes under it.
    label $w.go -image icon-next
    ztk::class $w.go add whatgo
    bind $w.go <ButtonRelease-1> hud::Press
    bind $w <Configure> hud::Say
}

proc hud::named {title about holds} {
    variable hold $holds
    variable name [list $title $about]
    Say
}

proc hud::status {who text {command ""}} {
    variable statuses
    if {$text eq ""} { dict unset statuses $who } else { dict set statuses $who [list $text $command] }
    Say
}

proc hud::says {} { variable talks; return $talks }

# The words of the app now, as {TEXT COMMAND}
proc hud::Status {} {
    variable statuses
    foreach who {ready chart} { if {[dict exists $statuses $who]} { return [dict get $statuses $who] } }
}

proc hud::Press {} {
    variable whats
    variable shown
    if {$shown} { {*}[lindex $whats 0] } else { {*}[lindex [Status] 1] }
}

proc hud::Say {} {
    variable what
    variable whats
    variable shown
    variable name
    variable talks
    variable pause
    if {![winfo exists $what]} return
    set status [Status]
    after cancel hud::Quiet
    if {$shown} {
        lassign $name title about
        # The line comes with its first words.
        if {$title eq "" && !$talks} return
        set text [Fitted [expr {[winfo width $what] - 52}] $title $about]
        set says [expr {$title eq "" ? "What is here" : "Open the report: $title"}]
        set arrow 1
    } elseif {$status ne ""} {
        lassign $status text command
        set says $text
        set arrow [expr {$command ne ""}]
    } else {
        if {$talks} { after $pause hud::Quiet }
        return
    }
    Set $what.name -text $text
    if {[dict get [ztk::accessible $what.name] -name] ne $says} { ztk::accessible $what.name -name $says }
    if {$arrow} { place $what.go -relx 1 -rely .5 -x -10 -anchor e } else { place forget $what.go }
    if {!$talks} { set talks 1; {*}[lindex $whats 1] }
}

proc hud::Quiet {} {
    variable whats
    variable talks 0
    {*}[lindex $whats 1]
}

# NAME and ABOUT in ROOM points. ABOUT goes first. A name that is too long loses
# its middle, because its end is the number of the light or of the buoy.
proc hud::Fitted {room name about} {
    set font {Inter -16 bold}
    if {$about ne "" && [font measure $font "$name · $about"] <= $room} { return "$name · $about" }
    if {$room < 60 || [font measure $font $name] <= $room} { return $name }
    set words [split $name]
    foreach n {1 0} {
        set end [join [lrange $words end-$n end]]
        if {[llength $words] > $n + 1 && [font measure $font $end] < $room * .6} {
            set start [lrange $words 0 end-[expr {$n + 1}]]
            while {[llength $start] > 1 && [font measure $font "[join $start]… $end"] > $room} { set start [lrange $start 0 end-1] }
            return "[join $start]… $end"
        }
    }
    return $name
}
