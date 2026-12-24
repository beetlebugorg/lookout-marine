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
#   hud::whatsize ROOM           {WIDTH HEIGHT} of the line now, with ROOM points
#                                for its width
#
# The words of the cross go before those of the app. It stands at the top, where
# the hand that moves the chart does not cover it. An alarm and a fault have
# their own place (alarm/banner.tcl, screen::note).
#
# The line is as large as its words. Its left and its upper edge never move, and
# the words stay where they are: only the right and the lower edge go. It grows
# at once, and gets smaller when the shorter words stood for a while, so it does
# not breathe in a drag. A name that is too long has two lines.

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
    variable lineroom 300
    # The size now, the one that it goes to, and the one that the words need
    variable linesize {120 40}
    variable linegoal {120 40}
    variable lineneed {120 40}
    # The size at the start of a step of growth, and the time
    variable linefrom {}
    variable linegrows ""
    variable lineshrinks ""
    # Milliseconds: a step of growth, and before it gets smaller
    variable linegrow 150
    variable linelate 1000
}

proc hud::what {w command changed} {
    variable what $w
    variable whats [list $command $changed]
    variable name {"" ""}
    variable statuses {}
    variable talks 0
    variable linegrows
    variable lineshrinks
    foreach id [list $linegrows $lineshrinks] { after cancel $id }
    after cancel hud::Quiet
    frame $w
    ztk::class $w add card small
    button $w.name -anchor w -justify left -command hud::Press
    ztk::class $w.name add what
    place $w.name -x 0 -y 0 -width 120 -height 40
    # The arrow has its own place, so no long name goes under it.
    label $w.go -image icon-next
    ztk::class $w.go add whatgo
    bind $w.go <ButtonRelease-1> hud::Press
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
    variable lineroom
    variable linesize
    variable linegoal
    variable lineneed
    if {![winfo exists $what]} return
    set status [Status]
    after cancel hud::Quiet
    if {$shown} {
        lassign $name title about
        # The line comes with its first words.
        if {$title eq ""} return
        set text [Fitted [expr {$lineroom - 58}] $title $about]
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
    # The arrow stays beside the first line.
    if {$arrow} { place $what.go -relx 1 -y 20 -x -10 -anchor e } else { place forget $what.go }
    set lines [split $text \n]
    set wide [tcl::mathfunc::max {*}[lmap line $lines { font measure {Inter -16 bold} $line }]]
    set lineneed [list [expr {min($lineroom, max(120, $wide + ($arrow ? 58 : 28)))}] [expr {[llength $lines] > 1 ? 58 : 40}]]
    if {!$talks} {
        set linesize $lineneed
        set linegoal $lineneed
        set talks 1
        Grow
        {*}[lindex $whats 1]
    } else Grow
}

proc hud::whatsize {space} {
    variable lineroom
    variable linesize
    variable linegoal
    variable lineneed
    if {$space != $lineroom} {
        set lineroom $space
        Say
        # A window with another size is no growth.
        set linegoal $lineneed
        set linesize $lineneed
        Fill
    }
    return $linesize
}

# Larger at once, and smaller later
proc hud::Grow {} {
    variable linegoal
    variable lineneed
    variable lineshrinks
    variable linelate
    lassign $linegoal w h
    lassign $lineneed w1 h1
    after cancel $lineshrinks
    Go [list [expr {max($w, $w1)}] [expr {max($h, $h1)}]]
    if {$linegoal ne $lineneed} { set lineshrinks [after $linelate [list hud::Go $lineneed]] }
}

proc hud::Go {to} {
    variable linegoal
    variable linesize
    variable linefrom
    variable linegrows
    if {$to ne $linegoal} {
        set linegoal $to
        set linefrom [list {*}$linesize [motion::Now]]
        after cancel $linegrows
        Edge
    }
    Fill
}

# The words have their full width from the start, and the edge shows them.
proc hud::Fill {} {
    variable what
    variable linegoal
    variable lineneed
    place $what.name -width [lindex $linegoal 0] -height [lindex $lineneed 1]
}

proc hud::Edge {} {
    variable what
    variable linegoal
    variable linesize
    variable linefrom
    variable linegrow
    variable linegrows
    if {![winfo exists $what]} return
    lassign $linefrom w h t
    lassign $linegoal w1 h1
    set left [expr {[motion::less] ? 0 : max(0, 1 - ([motion::Now] - $t) / double($linegrow)) ** 3}]
    set linesize [list [expr {round($w1 + ($w - $w1) * $left)}] [expr {round($h1 + ($h - $h1) * $left)}]]
    if {[winfo manager $what] ne ""} { place $what -width [lindex $linesize 0] -height [lindex $linesize 1] }
    if {$left > 0} { set linegrows [after 12 hud::Edge] }
}

proc hud::Quiet {} {
    variable whats
    variable talks 0
    {*}[lindex $whats 1]
}

# NAME and ABOUT in ROOM points. ABOUT goes first. A name that is too long gets a
# second line, and only one for two lines loses its middle, because its end is
# the number of the light or of the buoy.
proc hud::Fitted {room name about} {
    if {$about ne "" && [Fits $room "$name · $about"]} { return "$name · $about" }
    set words [split $name]
    if {$room < 60 || [Fits $room $name] || [llength $words] < 2} { return $name }
    set n [llength $words]
    while {$n > 1 && ![Fits $room [join [lrange $words 0 $n-1]]]} { incr n -1 }
    return "[join [lrange $words 0 $n-1]]\n[Ended $room [lrange $words $n end]]"
}

proc hud::Fits {room text} { expr {[font measure {Inter -16 bold} $text] <= $room} }

proc hud::Ended {room words} {
    if {[Fits $room [join $words]]} { return [join $words] }
    foreach n {1 0} {
        set end [join [lrange $words end-$n end]]
        if {[llength $words] > $n + 1 && [font measure {Inter -16 bold} $end] < $room * .6} {
            set start [lrange $words 0 end-[expr {$n + 1}]]
            while {[llength $start] > 1 && ![Fits $room "[join $start]… $end"]} { set start [lrange $start 0 end-1] }
            return "[join $start]… $end"
        }
    }
    return [join $words]
}
