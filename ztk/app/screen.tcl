# The chart screen: the chart, and the place of each part above it.
#
#   screen::open              makes the window
#   screen::layout            places the parts again
#   screen::note TEXT ?BAD?   a line at the top, or none for an empty TEXT
#   screen::scheme day|night
#
# A window below 800 points is narrow: the numbers have two lines, and a report
# is a sheet above them. Else it is wide.

namespace eval screen {
    variable night 0
    variable wide 1
    # Points to the edge of the window, between the parts, and of a button
    variable edge 12
    variable gap 12
    variable due 0
    # The length of the words of the scale. A longer one can need another place.
    variable scaled 0
}

proc screen::open {} {
    wm title . "Lookout Marine"
    # The chart is a widget of the program. A test has a canvas in its place.
    if {[llength [info commands ::lookout::view]]} { ::lookout::view .chart } else {
        canvas .chart -highlightthickness 0 -borderwidth 0 -background #c9edff
    }
    ztk::accessible .chart -name Chart
    place .chart -x 0 -y 0 -relwidth 1 -relheight 1
    chart::gestures .chart

    hud::compass .compass
    hud::zoom .zoom
    hud::follow .follow screen::layout
    frame .scale
    ztk::class .scale add card small
    hud::scale .scale
    frame .bar
    ztk::class .bar add card
    frame .bar.numbers
    ztk::class .bar.numbers add clear
    hud::numbers .bar.numbers
    frame .bar.line
    ztk::class .bar.line add rule
    frame .bar.buttons
    ztk::class .bar.buttons add clear
    foreach {id icon text command} {
        open charts "Open chart" chart::choose
        source signal "Boat data" boat::open
        night night Night screen::toggle
    } {
        button .bar.buttons.$id -image icon-$icon -text $text -compound top -command $command
        ztk::class .bar.buttons.$id add nav
    }

    # The rule of Jeremy: a tap of a finger opens the report, and a click of a
    # mouse does not. A click has the menu.
    bind .chart <<ChartTap>> {+screen::Tap %x %y %d}
    bind .chart <<ChartMenu>> {+chart::menu %x %y}
    bind . <Escape> pick::close
    alarm::watch screen::layout
    ready::watch screen::layout
    foreach {key steps} {plus 1 equal 1 KP_Add 1 minus -1 KP_Subtract -1} { bind . <Key-$key> [list ::lookout::chart zoom $steps] }
    bind .chart <Configure> {+screen::layout}
    app::on . <<LookoutView>> screen::Follow
    app::on . <<LookoutChart>> chart::State
    app::on . <<LookoutView>> chart::Behind
    layout
    if {[::lookout::mariner get scheme] eq "night"} { scheme night }
    chart::State
}

proc screen::Tap {x y kind} {
    if {$kind eq "touch"} { pick::ask $x $y } elseif {[pick::shown]} { pick::close }
}

# ---- The places

proc screen::layout {} {
    variable due
    # Many parts can ask in one turn.
    if {$due} return
    set due 1
    after idle screen::Layout
}

proc screen::Layout {} {
    variable due 0
    variable wide
    variable edge
    variable gap
    if {![winfo exists .chart]} return
    set w [winfo width .chart]
    set h [winfo height .chart]
    if {$w < 2} return
    set wide [expr {$w >= 800}]
    ztk::class . [expr {$wide ? "add" : "remove"}] wide
    set edge [expr {$wide ? 16 : 12}]
    Bar
    set high [winfo reqheight .bar]
    if {$wide} { place .bar -relx .5 -x 0 -rely 1 -y -$edge -anchor s -width {} } else {
        place .bar -relx 0 -x $edge -rely 1 -y -$edge -anchor sw -width [expr {$w - 2 * $edge}]
    }
    # The parts beside the bar go to its foot when they have room there.
    set side [expr {($w - [winfo reqwidth .bar]) / 2 - $edge - $gap}]
    set above [expr {$h - $edge - $high - $gap}]
    set foot [expr {$h - $edge}]
    set right [expr {$wide && $side >= [winfo reqwidth .zoom] ? $foot : $above}]
    set left [expr {$wide && $side >= [winfo reqwidth .scale] ? $foot : $above}]

    # On a narrow window a report takes the place of these.
    set sheet [expr {!$wide && [pick::shown]}]
    if {$sheet} { foreach p {.zoom .scale .follow} { place forget $p } } else {
        place .zoom -x [expr {$w - $edge}] -y $right -anchor se
        set next [expr {$right - [winfo reqheight .zoom] - $gap}]
        switch $::hud::form {
            on { place .follow -x [expr {$w - $edge}] -y $next -anchor se }
            back { place .follow -x $edge -y $left -anchor sw; incr left [expr {-$::hud::size - $gap}] }
            none { place forget .follow }
        }
        # Before the first chart there is no scale, and no empty box for it.
        if {[.scale.number cget -text] ne ""} { place .scale -x $edge -y $left -anchor sw } else { place forget .scale }
    }
    # From the top: the alarms, the messages, and the work on a new chart. A
    # narrow window has the compass below them. What finds no room there waits,
    # and the alarm goes before all others.
    set middle [expr {$wide ? $w - 2 * ($edge + $::hud::size + $gap) : $w - 2 * $edge}]
    set top [expr {$edge + [alarm::place $edge [expr {min(620, $middle)}] [expr {$h < 700 ? 1 : 2}]]}]
    set limit $above
    if {!$wide} {
        foreach part {.zoom .scale .follow} {
            if {[winfo manager $part] eq ""} continue
            set y [expr {[dict get [place info $part] -y] - [winfo reqheight $part]}]
            if {$y < $top} { place forget $part } else { set limit [expr {min($limit, $y)}] }
        }
    }
    if {$top > $edge} { incr top $gap }
    set under $top
    foreach {part text} {.note .note.text .ready .ready.name} {
        if {![winfo exists $part]} continue
        $text configure -wraplength [expr {max(80, min(440, $middle - 80))}]
        update idletasks
        set high [winfo reqheight $part]
        if {$top + $high > $limit} { place forget $part; continue }
        place $part -relx .5 -y $top -anchor n
        incr top [expr {$high + $gap}]
    }
    # The panel that a person opened lies on the others, below an alarm.
    if {[winfo exists .source]} {
        set room [expr {min(400, $w - 2 * $edge)}]
        foreach part {sub state} { .source.$part configure -wraplength [expr {$room - 40}] }
        place .source -relx .5 -y $under -anchor n -width $room
        raise .source
        if {[winfo exists .alert]} { raise .alert }
    }
    set low [expr {$wide ? $edge : $top}]
    if {$low + $::hud::size > $limit} { place forget .compass } else { place .compass -x [expr {$w - $edge}] -y $low -anchor ne }
    Report $w $h $above [expr {$wide ? $top : $low}]
    hud::cross .chart -top [expr {max($top, $low + $::hud::size)}] -bottom [expr {$h - $above}]
}

# The numbers and the buttons of the bar: one line, or two.
proc screen::Bar {} {
    variable wide
    set n .bar.numbers
    set b .bar.buttons
    foreach x [list $n $b .bar.line $n.speed $n.course $n.depth $b.open $b.source $b.night] { pack forget $x }
    if {$wide} {
        foreach x {speed course depth} { pack $n.$x -side left -padx 14; $n.$x.room configure -width 112 }
        foreach x {open source night} { pack $b.$x -side left }
        pack $n -side left -padx {14 8} -pady 12
        .bar.line configure -width 1 -height 1
        pack .bar.line -side left -fill y -pady 20
        pack $b -side left -padx 10
    } else {
        foreach x {speed course depth} { pack $n.$x -side left -expand 1; $n.$x.room configure -width 98 }
        foreach x {open source night} { pack $b.$x -side left -expand 1 }
        pack $n -fill x -padx 4 -pady {12 10}
        .bar.line configure -width 1 -height 1
        pack .bar.line -fill x -padx 16
        pack $b -fill x -pady {6 8}
    }
    update idletasks
}

# The report never covers its object, and all of it is in the window.
proc screen::Report {w h above first} {
    variable wide
    variable edge
    variable gap
    if {![pick::shown]} return
    set wrap [expr {($wide ? 370 : $w - 2 * $edge) - 90}]
    .report.title configure -wraplength $wrap
    .report.sub configure -wraplength [expr {$wrap + 40}]
    if {!$wide} {
        set high [expr {min(330, $above - $first - $::hud::size - $gap)}]
        place .report -x $edge -y $above -anchor sw -width [expr {$w - 2 * $edge}] -height $high
        # An object below the sheet comes up, one time.
        if {$::pick::touched ne ""} {
            set low [expr {$above - $high - 48}]
            set y [lindex $::pick::touched 1]
            if {$y > $low} { ::lookout::chart pan 0 [expr {max($low, 40) - $y}] }
            set ::pick::touched ""
        }
        Mark
        return
    }
    set wide_ 370
    set high [expr {min(340, $above - $first)}]
    set at [::lookout::chart pins]
    Mark
    lassign [expr {[dict exists $at report] ? [dict get $at report] : [list [expr {$w / 2}] [expr {$h / 2}]]}] x y
    set space 36
    # At the left of the object, else at its right.
    set left [expr {$x - $space - $wide_}]
    if {$left < $edge} { set left [expr {$x + $space}] }
    # The buttons at the right edge stay free.
    set last [expr {$w - $edge - $::hud::size - $gap - $wide_}]
    set left [expr {max($edge, min($left, $last))}]
    # With no room at a side, the chart moves one time.
    if {$::pick::touched ne "" && $x > $left - $space && $x < $left + $wide_} { ::lookout::chart pan [expr {$left - $space - $x}] 0 }
    set ::pick::touched ""
    set top [expr {max($first, min($y - 120, $above - $high))}]
    place .report -x [expr {round($left)}] -y [expr {round($top)}] -anchor nw -width $wide_ -height $high
}

proc screen::Mark {} {
    set at [::lookout::chart pins]
    if {![dict exists $at report]} { place forget .mark; return }
    lassign [dict get $at report] x y
    place .mark -x [expr {round($x)}] -y [expr {round($y)}] -anchor center -width 52 -height 52
    # Below the panels, and above the chart
    lower .mark .compass
}

# The object moved with the chart.
proc screen::Follow {} {
    variable scaled
    set s [string length [.scale.number cget -text][.scale.band cget -text][.scale.over cget -text]]
    if {$s != $scaled} { set scaled $s; layout }
    if {[pick::shown]} layout
}

# ---- The rest

proc screen::note {text {bad 0}} {
    # A bad message stays until a person closes it.
    if {!$bad && [winfo exists .note] && [winfo manager .note.close] ne ""} return
    if {$text eq ""} { destroy .note; return }
    if {![winfo exists .note]} {
        frame .note
        ztk::class .note add card small
        label .note.text -justify left
        button .note.close -image icon-close -width 40 -height 40 -command { destroy .note }
        ztk::accessible .note.close -name "Close the message"
        pack .note.text -side left -padx 16 -pady 12
    }
    .note.text configure -text $text
    if {$bad} { pack .note.close -side left -padx {0 6} } else { pack forget .note.close }
    layout
}

proc screen::toggle {} { variable night; scheme [expr {$night ? "day" : "night"}] }

proc screen::scheme {name} {
    variable night [expr {$name eq "night"}]
    ztk::class . [expr {$night ? "add" : "remove"}] night
    # The menus and the dialogs of the system follow.
    ztk::style scheme [expr {$night ? "dark" : "light"}]
    ::lookout::mariner set scheme $name
    set other [expr {$night ? "day" : "night"}]
    .bar.buttons.night configure -image icon-$other -text [string totitle $other]
}
