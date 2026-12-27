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
#                                COMMAND. "" ends the words of WHO. The first of
#                                "silent", "ready", "chart", "old", "editions", and
#                                "notice" has the line
#   hud::says                    1 while the line has words
#   hud::called                  the name of the thing under the cross as the line
#                                writes it, or "" with none. The words of the app
#                                are not in it
#
#   hud::whatsize ROOM           {WIDTH HEIGHT} of the line now, with ROOM points
#                                for its width
#   hud::whatwide                the width that it goes to
#   hud::whathigh                the height that it goes to with a name, or 0
#
# The arrow points down: the report opens there, out of this line, and the line is
# the first line of it (pick/report.tcl).
#
# The words of the cross go before those of the app. It stands at the top, where
# the hand that moves the chart does not cover it. An alarm and a fault have
# their own place (alarm/banner.tcl, screen::note).
#
# What the app says stands in the middle of the row of the buttons, and no alarm
# moves it (app/screen.tcl). The name of the thing under the cross stands at the
# left of that row, where its report opens.
#
# The line is as large as its words. With a name, its left and its upper edge
# never move, and the words stay where they are: only the right and the lower edge go. It grows
# at once, and gets smaller when the shorter words stood for a while, so it does
# not breathe in a drag. A name that is too long has two or three lines, and more with larger
# text.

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
    # The size that it goes to, and the one that the words need
    variable linegoal {120 40}
    variable lineneed {120 40}
    variable lineshrinks ""
    # Milliseconds before it gets smaller
    variable linelate 1000
}

proc hud::what {w command changed} {
    variable what $w
    variable whats [list $command $changed]
    variable name {"" ""}
    variable statuses {}
    variable talks 0
    variable lineshrinks
    after cancel $lineshrinks
    after cancel hud::Quiet
    frame $w
    ztk::class $w add card small
    button $w.name -anchor w -justify left -command hud::Press
    ztk::class $w.name add what
    place $w.name -x 0 -y 0 -width 120 -height 40
    # The arrow has its own place, so no long name goes under it.
    label $w.go -image icon-arrow0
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
    Strip
    Say
}

proc hud::says {} { variable talks; return $talks }

proc hud::called {} {
    variable name
    variable lineroom
    lassign $name title about
    if {$title eq ""} { return "" }
    Fitted [expr {$lineroom - 62}] $title $about
}

# The words of the app now, as {TEXT COMMAND}
proc hud::Status {} {
    variable statuses
    foreach who {silent ready chart old editions notice} { if {[dict exists $statuses $who]} { return [dict get $statuses $who] } }
}

# 1 when the words of the app now are about safety
proc hud::Dangerous {} {
    variable statuses
    foreach who {ready chart old editions notice} { if {[dict exists $statuses $who]} { return [expr {$who eq "old"}] } }
    return 0
}

proc hud::Press {} {
    variable whats
    variable shown
    if {$shown} { {*}[lindex $whats 0] } else { {*}[lindex [Status] 1] }
}

# The font of the line. Very large words get twice their size at most, so a low window
# has each word whole. The line draws with the font that measures it.
proc hud::Letters {} { expr {[letters::huge] ? [list Inter [expr {-round(16 * min(2.0, $::letters::now))}] bold] : [letters 16 bold]} }

proc hud::Say {} {
    variable what
    variable whats
    variable shown
    variable name
    variable talks
    variable pause
    variable lineroom
    variable linegoal
    variable lineneed
    # The words wait too while somebody presses on an alarm (screen::Free).
    if {![winfo exists $what] || [alarm::pressed]} return
    set status [Status]
    after cancel hud::Quiet
    if {$shown} {
        lassign $name title about
        # The line comes with its first words.
        if {$title eq ""} return
        set text [called]
        set lines [split $text \n]
        set says [expr {$title eq "" ? "What is here" : "Open the report: $title"}]
        set arrow 1
    } elseif {$status ne ""} {
        lassign $status text command
        set says $text
        set lines [split [Fitted [expr {$lineroom - 28 - 4 * [letters::huge]}] $text ""] \n]
        # A page opens from the foot, so no arrow points down to it.
        set arrow 0
    } else {
        if {$talks} { after $pause hud::Quiet }
        return
    }
    Set $what.name -text [join $lines \n]
    Set $what.name -font [expr {[letters::huge] ? [Letters] : "TkDefaultFont"}]
    if {[dict get [ztk::accessible $what.name] -name] ne $says} { ztk::accessible $what.name -name $says }
    # The arrow stays beside the first line.
    if {$arrow} { place $what.go -relx 1 -y [expr {[High 1] / 2}] -x -10 -anchor e } else { place forget $what.go }
    set wide [tcl::mathfunc::max {*}[lmap line $lines { font measure [Letters] $line }]]
    set lineneed [list [expr {min($lineroom, max(120, $wide + ($arrow ? 62 : 28) + 4 * [letters::huge]))}] [High [llength $lines]]]
    if {!$talks} {
        motion::size $what {*}$lineneed
        set linegoal $lineneed
        set talks 1
        Grow
        {*}[lindex $whats 1]
    } else Grow
}

# The height of N lines: 40 and 56, and more for larger text
proc hud::High {n} { expr {max(24 + 16 * $n, 16 + $n * [font metrics [Letters] -linespace])} }

proc hud::whatsize {space} {
    variable what
    variable lineroom
    variable linegoal
    variable lineneed
    if {$space != $lineroom} {
        set lineroom $space
        Say
        # A window with another size is no growth.
        set linegoal $lineneed
        motion::size $what {*}$lineneed
        Fill
    }
    return [motion::size $what]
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
    variable what
    variable whats
    variable linegoal
    set other [expr {$linegoal ne $to}]
    set linegoal $to
    Fill
    motion::grow $what {*}$to
    # The words of the app stand in the middle of their row, so another width
    # needs another place.
    if {$other} { {*}[lindex $whats 1] }
}

# The width that the line goes to
proc hud::whatwide {} { variable linegoal; lindex $linegoal 0 }

# The height that the line goes to with a name from the cross, or 0
proc hud::whathigh {} {
    variable linegoal
    expr {[says] && [called] ne "" ? [lindex $linegoal 1] : 0}
}

# The words have their full width from the start, and the edge shows them.
proc hud::Fill {} {
    variable what
    variable linegoal
    variable lineneed
    place $what.name -width [lindex $linegoal 0] -height [lindex $lineneed 1]
}

proc hud::Quiet {} {
    variable whats
    variable talks 0
    {*}[lindex $whats 1]
}

# NAME and ABOUT in ROOM points. ABOUT goes first. A name that is too long gets a
# second and a third line, and more with larger text, so "Dangerous submerged wreck
# in channel" keeps its wreck in the smallest window. Only one that is still too long
# loses its middle, because its end is the number of the light or of the buoy.
proc hud::Fitted {room name about} {
    if {$about ne "" && [Fits $room "$name · $about"]} { return "$name · $about" }
    set words [split $name]
    if {$room < 60 || [Fits $room $name]} { return $name }
    set most [expr {int(ceil(2.5 * $::letters::now))}]
    set lines {}
    while {[llength $words] && [llength $lines] < $most - 1} {
        set n [llength $words]
        while {$n > 1 && ![Fits $room [join [lrange $words 0 $n-1]]]} { incr n -1 }
        # No number alone in the last line
        if {$n > 2 && $n == [llength $words] - 1 && [Fits $room [join [lrange $words end-1 end]]]} { incr n -1 }
        lappend lines [Clipped $room [join [lrange $words 0 $n-1]]]
        set words [lrange $words $n end]
    }
    if {[llength $words]} { lappend lines [Ended $room $words] }
    return [join $lines \n]
}

proc hud::Fits {room text} { expr {[font measure [Letters] $text] <= $room} }

proc hud::Ended {room words} {
    if {[Fits $room [join $words]]} { return [join $words] }
    foreach n {1 0} {
        set end [join [lrange $words end-$n end]]
        if {[llength $words] > $n + 1 && [font measure [Letters] $end] < $room * .6} {
            set start [lrange $words 0 end-[expr {$n + 1}]]
            while {[llength $start] && ![Fits $room "[join $start]… $end"]} { set start [lrange $start 0 end-1] }
            return "[join $start]… $end"
        }
    }
    return [Clipped $room [join $words]]
}

# TEXT with fewer letters, when not even one word has room
proc hud::Clipped {room text} {
    if {[Fits $room $text]} { return $text }
    while {[string length $text] > 1 && ![Fits $room $text…]} { set text [string range $text 0 end-1] }
    return [string trimright $text]…
}
