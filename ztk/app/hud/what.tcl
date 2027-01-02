# The line at the top of the window. It names what lies under the cross, and it is away
# with nothing to name:
#
#   hud::what W COMMAND COMMAND2 makes the line. COMMAND opens the report of the
#                                thing under the cross, and COMMAND2 runs when the
#                                line comes or goes
#   hud::named NAME ABOUT HOLD   what lies under the cross. With HOLD the cross
#                                stays for the thing
#   hud::says                    1 while the line has words
#   hud::called                  the name as the line writes it, or "" with none
#   hud::whatsize WIDTH          {WIDTH HEIGHT} of the line now, when it is WIDTH
#                                points wide
#   hud::whattop                 the upper edge of it on the bar
#   hud::whathigh                the height that it goes to with a name, or 0
#
# What the app says is in the bar (hud/strip.tcl), and it comes from here:
#
#   hud::status WHO TEXT ?COMMAND?
#                                such as "Finding your charts…". A press runs
#                                COMMAND. "" ends the words of WHO. The first of
#                                "silent", "old", "tiles", "ready", "chart",
#                                "editions", and "notice" has the line. The first
#                                three are about safety, and no count hides them.
#                                "tiles" is here only when the cell of the chart
#                                has no words for it
#
# The arrow points down: the report opens there, out of this line, and the line is
# the first line of it (pick/report.tcl). It stands at the top, where the hand that
# moves the chart does not cover it. An alarm and a fault have their own place
# (alarm/banner.tcl, screen::note).
#
# The line lies on the bar at the top (hud/top.tcl), and it has one width and one place
# in a window, whatever its words are. So nothing jumps while a finger moves the chart.
# A name that is too long has two or three lines, and more with larger text. Then the
# lower edge goes down at once, and up again when the shorter name stood for a while.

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
    ztk::class $w add clear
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
    foreach who {silent old tiles ready chart editions notice} {
        if {$who eq "tiles" && ![Cellless]} continue
        if {[dict exists $statuses $who]} { return [dict get $statuses $who] }
    }
}

# 1 when the words of the app now are about safety
proc hud::Dangerous {} {
    variable statuses
    expr {[dict exists $statuses silent] || [dict exists $statuses old] || [dict exists $statuses tiles] && [Cellless]}
}

# 1 when no cell in the bar has the words about missing tiles. That of a phone has only a sign.
proc hud::Cellless {} { variable narrow; expr {$narrow || "chart" ni [uppers]} }

proc hud::Press {} {
    variable whats
    variable shown
    if {$shown} { {*}[lindex $whats 0] }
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
    after cancel hud::Quiet
    if {!$shown} { if {$talks} { after $pause hud::Quiet }; return }
    lassign $name title about
    # The line comes with its first words.
    if {$title eq ""} return
    set lines [split [called] \n]
    set says "Open the report: $title"
    Set $what.name -text [join $lines \n]
    Set $what.name -font [expr {[letters::huge] ? [Letters] : "TkDefaultFont"}]
    if {[dict get [ztk::accessible $what.name] -name] ne $says} { ztk::accessible $what.name -name $says }
    # The arrow stands in the middle of one line or two.
    place $what.go -relx 1 -y [expr {[High [expr {min(2, [llength $lines])}]] / 2}] -x -10 -anchor e
    set lineneed [list $lineroom [High [llength $lines]]]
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
    if {[winfo manager $what] eq "place"} { place $what -y [whattop] }
}
# Its upper edge: the words of now are in the middle of the bar, and more lines begin at
# the upper edge of it.
proc hud::whattop {} {
    variable topedge
    variable size
    variable lineneed
    expr {$topedge + max(0, ($size - [lindex $lineneed 1]) / 2)}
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
