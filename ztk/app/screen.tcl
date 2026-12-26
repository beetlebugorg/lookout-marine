# The chart screen: the chart, and the place of each part above it.
#
#   screen::open              makes the window
#   screen::layout            places the parts again
#   screen::note TEXT ?BAD?   a line at the top, or none for an empty TEXT
#   screen::scheme day|night
#   screen::turn ?ON?         shows or hides the controls of a small window
#
# A small window is almost all chart. At rest it has one card with the numbers at
# the foot, and a short bar of the scale. "Back to boat", the compass, and a
# message show only when they have something to say. A press on the card makes
# it higher, and the buttons show above the numbers, which stay where they are.
# Plus and minus show too. A press on the chart, a move of it, or an open page
# puts them away.
#
# A window below 800 points is narrow: the numbers have two lines, and a report
# is a sheet above them. Else it is wide.
#
# The bar at the foot has the whole width of the window in each form, and the
# scale and the zoom buttons stand above its two ends. On a wide window its
# numbers and its buttons share the room.
#
# The chart fills the window, also behind the notch and the bars of a phone. All
# parts above it stay clear of those.

namespace eval screen {
    # The places of the parts at the right edge, while a layout runs (Stand)
    variable stands {}
    # Points between the middle of the ring and a report, and the place that a
    # report tells about, see Carry
    variable clear 48
    variable touched {}
    # The size of the window at the last places, 1 when places wait for the end of a press
    # on an alarm, and what the alarms need at the top (Kept)
    variable size {}
    variable owed 0
    variable kept {}
    variable carried 0
    # The size that the report goes to, and where the core had the ring before the
    # chart moved
    variable goal {}
    variable ring {}
    # 0 when a person moved the chart since the report came
    variable rests 1
    variable night 0
    variable wide 1
    # Points to the edge of the window, between the parts, and of a button
    variable edge 12
    variable gap 12
    variable due 0
    # The length of the words of the scale. A longer one can need another place.
    variable scaled 0
    # 1 for a window with the two states, 1 while its controls show, and 1 when
    # they stay until a person closes them
    variable compact 0
    variable opened 0
    variable stay 0
    # The height that the card at the foot goes to, and the parts above it, each
    # with its last y
    variable riding 0
    variable rides {}
}

proc screen::turn {{on ""}} {
    variable compact
    variable opened
    if {!$compact} return
    set new [expr {$on eq "" ? !$opened : $on}]
    if {$new == $opened} return
    set opened $new
    .bar.turn configure -image [expr {$new ? "icon-close" : "icon-list"}]
    ztk::accessible .bar.turn -name [expr {$new ? "Hide the buttons" : "Show the buttons"}]
    hud::Fix
    layout
}

# Puts the controls away. It gives 1 when they were there.
proc screen::rest {} {
    variable compact
    variable opened
    variable stay
    if {!$compact || !$opened || $stay} { return 0 }
    turn 0
    return 1
}


proc screen::open {} {
    variable scaled 0
    wm title . "Lookout Marine"
    # The chart is a widget of the program. A test has a canvas in its place.
    if {[llength [info commands ::lookout::view]]} { ::lookout::view .chart } else {
        canvas .chart -highlightthickness 0 -borderwidth 0 -background #c9edff
    }
    ztk::accessible .chart -name Chart
    place .chart -x 0 -y 0 -relwidth 1 -relheight 1
    chart::gestures .chart
    motion::begin

    hud::compass .compass
    hud::zoom .zoom
    hud::follow .follow screen::layout
    frame .scale
    ztk::class .scale add card small
    hud::scale .scale
    hud::picture .picture screen::layout
    frame .bar
    ztk::class .bar add card
    # The form that the bar has now
    variable form ""
    # The field that the page scrolled to, and the height for it
    variable seen {}
    hud::work .bar.work
    set ::chart::seen 0
    frame .bar.numbers
    ztk::class .bar.numbers add clear
    foreach w {.bar .bar.numbers .bar.work .bar.work.done} { bindtags $w [linsert [bindtags $w] 1 HudRest] }
    hud::numbers .bar.numbers
    hud::fix .bar.numbers.fix
    hud::what .what aim::open screen::layout
    set ::hud::changed screen::layout
    button .bar.turn -image icon-list -width 48 -height 38 -command screen::turn
    ztk::accessible .bar.turn -name "Show the buttons"
    frame .bar.line
    ztk::class .bar.line add rule
    frame .bar.buttons
    ztk::class .bar.buttons add clear
    foreach {id icon text command} {
        charts charts Charts {page::open Charts}
        source signal "Boat data" {page::open "Boat data"}
        night night Night screen::toggle
        settings settings Settings {page::open Settings}
    } {
        button .bar.buttons.$id -image icon-$icon -text $text -compound top -command $command
        ztk::class .bar.buttons.$id add nav
    }

    # The rule of Jeremy: a tap of a finger moves the chart until the place is under
    # the cross. A click of a mouse does not. It has the menu.
    bind .chart <<ChartTap>> {+screen::Tap %x %y %d}
    tip::open
    set ::hud::names aim::look
    bind .chart <<ChartMenu>> {+screen::Hold %x %y %d}
    screen::Scale

    # A press on another part closes the card of a resting finger. The chart does
    # it by itself.
    bind . <Button-1> {+if {[hold::shown] && ![string match .hold* %W] && ![string match .chart* %W]} hold::close}
    bind . <Escape> screen::Escape
    tkdnd::drop_target register . DND_Files
    bind . <<DropEnter>> {screen::note "Let go to add this to your charts."}
    bind . <<DropLeave>> {screen::note ""}
    bind . <<Drop:DND_Files>> {chart::Dropped %D}
    # A file that another app opens in this one, such as the Finder or a mail
    bind . <<OpenFile>> {chart::Dropped [list %d]}
    commands::keys .
    menu::open .menu .bar.buttons.more
    # The item in the menu of a Mac
    if {[tk windowingsystem] eq "aqua"} { proc ::tk::mac::ShowPreferences {} { page::open Settings } }
    alarm::watch screen::layout
    noaa::start
    looks::start
    online::credit .credit
    online::start
    ready::watch
    foreach {key steps} {plus 1 equal 1 KP_Add 1 minus -1 KP_Subtract -1} { bind . <Key-$key> [list screen::Key %W [list ::lookout::chart zoom $steps]] }
    foreach {key step} {Down 1 Up -1} { bind . <Key-$key> [list screen::Key %W [list screen::Object $step]] }
    bind .chart <Configure> {+screen::layout}
    bind .scale <Configure> {+screen::Beside %w}
    bind .chart <<ChartMoved>> {+screen::Moved}
    bind .chart <<ChartTouch>> {+ripple::touch %x %y}
    bind . <<Insets>> {+screen::layout}
    bind . <FocusIn> {+if {[string match .page.* %W] || [string match .goto.* %W]} screen::layout}
    app::on . <<LookoutView>> screen::Follow
    app::on . <<LookoutChart>> chart::State
    app::on . <<LookoutView>> chart::Behind
    app::on . <<LookoutMariner>> screen::Scheme
    app::on . <<LookoutMariner>> page::refresh
    app::on . <<LookoutChart>> page::refresh
    app::on . <<LookoutChart>> font::Choose
    app::on . <<LookoutMariner>> font::Choose
    layout
    Scheme
    chart::State
}

# A key with no Ctrl belongs to the field that a person writes in.
proc screen::Key {w command} {
    if {[winfo class $w] ni {Entry TEntry Text}} { {*}$command }
}

# The arrows go through the objects of a report. An open page has its own use for
# them.
proc screen::Object {step} {
    if {[pick::shown] && [page::at] eq "" && [llength $::pick::things] > 1} { pick::Next $step }
}

# The scale is a button too: a press opens the field for another one.
proc screen::Scale {} {
    foreach w [list .scale {*}[winfo children .scale] {*}[winfo children .scale.bar]] {
        bind $w <ButtonRelease-1> { goto::scale }
        $w configure -cursor hand2
    }
    .scale configure -takefocus 1
    bind .scale <Key-space> { goto::scale }
    bind .scale <Key-Return> { goto::scale }
    ztk::accessible .scale -role button -name "Change the scale"
}

# One press closes one thing: the panel, then the report below it. A message of
# a fault is last, because a person has to read it.
proc screen::Escape {} {
    if {[hold::shown]} { hold::close; return }
    if {[winfo exists .goto]} goto::close elseif {[page::at] eq "" && [rest]} return elseif {[page::at] ne ""} page::back elseif {[pick::shown]} pick::close elseif {[winfo exists .note.close] && [winfo manager .note.close] ne ""} { .note.close invoke }
}

# A person who moves on with the cross is done with the report that it opened.
proc screen::Moved {} {
    variable touched {}
    variable rests 0
    if {$::pick::homing} { motion::end .report }
    hold::close
    rest
    if {[aim::shows]} pick::close
}

# A finger that rests gets a card beside itself, and a mouse gets a menu.
proc screen::Hold {x y kind} {
    if {$kind ne "touch"} { chart::menu $x $y; return }
    if {[page::shown] && [beside] eq ""} { page::close; return }
    pick::close
    hold::at $x $y
}

proc screen::Tap {x y kind} {
    if {[hold::shown]} { hold::close; return }
    # A press beside an open page closes it, and does nothing else. On a large
    # window the page stands beside the chart, and the chart has its own work.
    if {[page::shown] && [beside] eq ""} { page::close; return }
    if {[rest]} return
    # The cross itself opens the report too, as a thumb does not reach the top.
    if {$::hud::shown && [aim::on $x $y]} { aim::open; return }
    # A click with a mouse opens a vessel, and nothing else of the chart.
    if {$kind ne "touch"} { pick::ask $x $y symbol; return }
    # The chart goes to the new place, and not back.
    variable touched {}
    variable rests 0
    pick::close
    Bring $x $y
}

# Glides the chart until the point X Y is under the cross. The line at the top
# names the place at once.
proc screen::Bring {x y} {
    lassign [hud::Middle] mx my
    hud::Hand touch
    ::lookout::chart place $x $y -command [list screen::Name $x $y]
    # `chart go` takes the place for the middle of the window, and the cross can
    # stand higher.
    ::lookout::chart place [expr {[winfo width .chart] / 2.0 + $x - $mx}] [expr {[winfo height .chart] / 2.0 + $y - $my}] -command screen::Glide
}

proc screen::Name {x y status at args} { if {$status eq "ok"} { aim::goes $at $x $y } }

proc screen::Glide {status at args} {
    if {$status ne "ok"} return
    motion::near [list ::lookout::chart go {*}$at]
}

# ---- The places

proc screen::layout {} {
    variable due
    # Many parts can ask in one turn.
    if {$due} return
    set due 1
    after idle screen::Layout
}

# The points that the notch, the bars, and the keyboard of a phone cover.
proc screen::insets {} { tk insets . }

# The first and the last x and y for a part: LEFT TOP RIGHT BOTTOM.
proc screen::Room {w h} {
    variable edge
    set in [insets]
    foreach side {left top right bottom} {
        set n [dict get $in $side]
        lappend free [expr {$n ? max($edge, $n + 4) : $edge}]
    }
    lassign $free left top right bottom
    list $left $top [expr {$w - $right}] [expr {$h - $bottom}]
}

proc screen::Layout {} {
    variable due 0
    variable owed
    variable size
    if {![winfo exists .chart]} return
    set was [list [winfo width .chart] [winfo height .chart]]
    # Nothing moves under a press on an alarm. Only a window of another size does.
    if {[alarm::pressed] && $was eq $size} { set owed 1; return }
    set owed 0
    set size $was
    Place
    # The parts ask for an update to know their size, and a new size of the
    # window can come right then, as in full screen. So the places are old.
    if {[winfo exists .chart] && [list [winfo width .chart] [winfo height .chart]] ne $was} layout
}

# The press on the alarm is over: what waited for it comes now.
proc screen::Free {} {
    variable owed
    if {![winfo exists .chart]} return
    hud::Say
    if {$owed} layout
}

# What the alarms of now need at the top, in a window of this size: the height of the
# highest name so far, and 1 when an alarm had to take the place of the buttons.
proc screen::Kept {w h} {
    variable kept
    if {![winfo exists .alert] || [lrange $kept 0 1] ne [list $w $h]} { set kept [list $w $h 0 0] }
    lrange $kept 2 3
}

proc screen::Place {} {
    variable wide
    variable edge
    variable gap
    variable compact
    variable opened
    if {![winfo exists .chart]} return
    set w [winfo width .chart]
    set h [winfo height .chart]
    if {$w < 2} return
    set free [expr {$w - [dict get [insets] left] - [dict get [insets] right]}]
    # A phone on its side has no height for a bar of two lines. The bar in one
    # line needs 720 points.
    set edge 16
    lassign [Room $w $h] x0 y0 x1 y1
    set wide [expr {$free >= 800 || ($h < 480 && $x1 - $x0 >= 720)}]
    ztk::class . [expr {$wide ? "add" : "remove"}] wide
    ztk::class . [expr {$w < 360 ? "add" : "remove"}] slim
    # A menu that opens to the side has no room on a small panel, such as one of
    # 800 by 480 or 1024 by 600.
    set compact [expr {!$wide || $h <= 600}]
    set rest [expr {$compact && !$opened}]
    variable more [menu::more $compact]
    set edge [expr {$compact ? 8 : 16}]
    set gap [expr {$compact ? 8 : 12}]
    lassign [Room $w $h] x0 y0 x1 y1
    set center [expr {($x0 + $x1) / 2}]
    hud::scaleform $rest
    hud::followform $rest
    variable stay
    set ::hud::busy [expr {($compact && $opened && !$stay) || [aim::shows] || $::pick::homing}]
    set ::hud::keeps [expr {[aim::shows] || $::pick::homing}]
    set ::hud::still [expr {$rest ? 4000 : 0}]
    Bar $free [expr {$x1 - $x0}]
    if {$compact} {
        set high [Card [expr {$x1 - $x0}] $rest]
        lassign [motion::size .bar] width_ high_
        place .bar -x $x0 -y $y1 -anchor sw -width $width_ -height $high_
    } else {
        set high [winfo reqheight .bar]
        place .bar -x $x0 -y $y1 -anchor sw -width [expr {$x1 - $x0}] -height {}
    }
    # The bar has the whole width, and the other parts stand above it.
    set above [expr {$y1 - $high - $gap}]
    set right $above
    set left $above

    # The parts of the right edge get their places here, and a page or a report below
    # changes them. Stood brings them there, when the last place is known.
    variable stands [dict create .compass "" .zoom "" .follow ""]
    if {!$rest} { Stand .zoom "" -x $x1 -y $right -anchor se }
    set next [expr {$right - [winfo reqheight .zoom] - $gap}]
    # The button of the boat and the scale get another place and form when the bar
    # opens: they glide there (motion::put), and follow the bar at once after that.
    set form [expr {!$rest ? $::hud::form : $::hud::form eq "back" || $::hud::known eq "lost" ? "rest" : "none"}]
    switch $form {
        rest { Stand .follow rest -x $x1 -y $right -anchor se -width {} -height {} }
        on {
            # On a phone on its side it has no room below the compass.
            if {$wide && $next - $::hud::size < $y0 + $::hud::size + $gap} {
                Stand .follow on-left -x $x0 -y $left -anchor sw -width {} -height {}
                incr left [expr {-$::hud::size - $gap}]
            } else { Stand .follow on -x $x1 -y $next -anchor se -width {} -height {} }
        }
        back { Stand .follow back -x $x0 -y $left -anchor sw -width [expr {max([winfo reqwidth .follow], [winfo reqwidth .scale])}] -height {}; incr left [expr {-$::hud::size - $gap}] }
    }
    # Before the first chart there is no scale, and no empty box for it.
    if {[.scale.number cget -text] ne ""} { motion::put .scale $rest,$form -x $x0 -y $left -anchor sw -width {} -height {} } else { motion::unput .scale }
    Picture $x0 $x1 $left
    # From the top: the row of the menu and the compass, with the line of the
    # words between them, then the alarms, then the messages. What finds no room
    # waits, and the alarm goes before all others. So a message moves no button
    # from under a finger, and no words from under an eye. In a narrow window an
    # open page covers that row.
    set covered [expr {!$wide && [page::shown]}]
    # An alarm and a message stand below the row of the buttons in each window, so
    # the line with the words keeps its place in that row. With none of them, a page
    # and a report have a wide window from `base` on, as before.
    set base [expr {$wide || $covered ? $y0 : $y0 + $::hud::size + $gap}]
    # A name of three lines is higher than the buttons, and an alarm never lies on it.
    # It goes down for a higher name, and not up again before its answer.
    lassign [Kept $w $h] most tight
    set named [expr {max($most, [pick::shown] ? 0 : [hud::whathigh])}]
    set first [expr {$covered ? $y0 : $y0 + $gap + ($named > $::hud::size ? ($::hud::size - 40) / 2 + $named : $::hud::size)}]
    set middle [expr {$x1 - $x0}]
    set across [expr {min(620, $middle)}]
    # At the foot it stands above the parts that are in its way. An open page of a
    # narrow window covers the chart, so nothing is under the place at the top.
    set foot [expr {$covered ? 0 : $above}]
    foreach part {.scale .follow .zoom .picture} {
        set at [Where $part]
        if {$at eq ""} continue
        set size [winfo reqwidth $part]
        set from [expr {[dict get $at -anchor] eq "sw" ? [dict get $at -x] : [dict get $at -x] - $size}]
        if {$from < $center + $across / 2 && $from + $size > $center - $across / 2} {
            set foot [expr {min($foot, [dict get $at -y] - [winfo reqheight $part] - $gap)}]
        }
    }
    set alarms [list $across [expr {$h < 700 ? 1 : 2}] $foot]
    set top [expr {$first + [alarm::place $center $first {*}$alarms]}]
    # A small phone on its side has no room for an alarm between the buttons and
    # the numbers. The alarm goes before the buttons there.
    set small [expr {!$covered && $top > $first && ($tight || $top > $above)}]
    variable kept
    if {!$covered && [winfo exists .alert]} { set kept [list $w $h $named [expr {$tight || $small}]] }
    if {$small} {
        set covered 1
        set first $y0
        set base $y0
        set top [expr {$first + [alarm::place $center $first {*}$alarms]}]
    }
    # An alarm at the foot is the end of the room for all that follows.
    if {[alarm::low]} { set above [expr {[alarm::upper] - $gap}] }
    set limit $above
    Credit $x0 $x1 $left
    if {!$wide || $h < 480} {
        foreach part {.zoom .scale .picture .follow .credit} {
            set at [Where $part]
            if {$at eq ""} continue
            set y [expr {[dict get $at -y] - [winfo reqheight $part]}]
            if {$y < $top} { Gone $part } else { set limit [expr {min($limit, $y)}] }
        }
    }
    if {$top > $first} { incr top $gap }
    set under [expr {$top > $first ? $top : $base}]
    if {[motion::here .note]} {
        .note.text configure -wraplength [expr {max(80, min(440, $middle - 80))}]
        update idletasks
        set high [winfo reqheight .note]
        if {$top + $high > $limit} { place forget .note } else {
            place .note -x $center -y $top -anchor n -width [expr {$wide ? {} : $x1 - $x0}]
            incr top [expr {$high + $gap}]
        }
    }
    # The panel that a person opened lies on the others, below an alarm.
    foreach panel .goto {
        if {![winfo exists $panel]} continue
        set room [expr {min(400, $x1 - $x0)}]
        foreach part {sub state} { if {[winfo exists $panel.$part]} { $panel.$part configure -wraplength [expr {$room - 40}] } }
        place $panel -x $center -y $under -anchor n -width $room
        Above $panel $under $h
        raise $panel
        if {[winfo exists .alert]} { raise .alert }
    }
    foreach {part x anchor} [list .compass $x1 ne .menu $x0 nw] {
        if {![winfo exists $part]} continue
        if {$covered || $y0 + $::hud::size > $limit || ($part eq ".menu" && $more)} { Gone $part } elseif {$part eq ".compass"} { Stand .compass "" -x $x -y $y0 -anchor $anchor } else { place $part -x $x -y $y0 -anchor $anchor }
    }
    # The line with the words (hud/what.tcl): between the menu and the compass, and
    # always in their row. A report and a page go before it.
    set x [expr {$x0 + ([winfo exists .menu] && [winfo manager .menu] ne "" ? $::hud::size + $gap : 0)}]
    set room [expr {min(480, $x1 - $::hud::size - $gap - $x)}]
    # What stands side by side has one top line: the line with the words begins
    # where the menu and the compass begin, and so does the report that it becomes.
    set line [list $x $y0]
    if {[page::shown] || [pick::shown]} hold::close
    hold::stand $x0 $y0 $x1 $above
    if {[page::shown]} { Page $x0 $y0 $x1 $y1 $w $h $above $under }
    hud::cross .chart -top [expr {$rest ? ($top > $first ? $top : $y0) : max($top, $y0 + $::hud::size)}] -bottom [expr {$h - $above}]
    # In a low window the report stands beside the cross. The line is no wider than
    # that, so its words stay where they are when it becomes the report.
    lassign [Half {*}$line $room $above] room
    # A report on its way back is the line until its end.
    # A page of a wide window stands at the left, and the words of the app are in
    # the middle of the chart beside it: charts can get ready while a person
    # types the draft of the boat, and the count says so.
    set beside [expr {$wide && [page::shown] && ![pick::shown] && [hud::called] eq ""}]
    # The page stands at the right, and the compass at its left.
    set last [expr {$x1 - $::hud::size - $gap}]
    if {$beside} {
        set last [expr {[dict get [place info .page] -x] - 2 * $gap - $::hud::size}]
        if {$last - $x < 200} { set beside 0 }
    }
    set start $x
    set mid [expr {$beside ? ($x + $last) / 2 : $center}]
    if {![hud::says] || $covered || [pick::shown] || ([page::shown] && !$beside) || ([winfo exists .report] && $::pick::top)} { place forget .what } else {
        # What the app says stands in the middle of the row, and the name of the
        # thing under the cross at its left, where its report opens.
        if {[hud::called] eq ""} {
            # In the middle when the words fit there, as on a panel. A small phone
            # has less room at the right of the middle than the words need, so
            # they go to the left as far as it takes to be whole.
            set end $last
            lassign [hud::whatsize [expr {min(480, max(120, $end - $start))}]] wide_ high_
            set left_ [expr {max($start, min($mid - [hud::whatwide] / 2, $end - [hud::whatwide]))}]
            place .what -x $left_ -y [lindex $line 1] -anchor nw -width $wide_ -height $high_
        } else {
            lassign [hud::whatsize $room] wide_ high_
            place .what -x $x -y [lindex $line 1] -anchor nw -width $wide_ -height $high_
        }
    }
    # A report never lies on an alarm or on a message.
    if {$top > $first} { set line [list $x $top] }
    # In a narrow window the report has the whole width, and the compass goes below it.
    if {!$wide && [pick::shown]} { set room [expr {$x1 - [lindex $line 0]}] }
    if {[pick::shown] && (!$wide || ($::pick::line && ![page::shown]))} { Under {*}$line $room $above } else {
        Report $x0 $x1 $above [expr {$top > $first ? $top : $base}]
    }
    # What covers the foot of the chart does not cover the credit.
    foreach part .page {
        if {![motion::here $part] || [winfo manager $part] eq ""} continue
        if {$wide && $part eq ".page"} { Credit $x0 [expr {[dict get [place info $part] -x] - $gap}] $above } elseif {!$wide} { Credit $x0 $x1 [Top $part] }
    }
    Stood
    Ride
    # A lost position is there at once.
    motion::shown [list .zoom .scale .picture .compass .note .credit {*}[expr {$::hud::known eq "lost" ? "" : ".follow"}]]
    if {[winfo exists .start]} { start::Place $x0 $y0 $x1 $y1 }
}

# The card with the numbers on a small window. It gets higher for the buttons, and
# the numbers stay at its foot. It gives the height that it goes to.
proc screen::Card {width rest} {
    variable riding
    set low [winfo reqheight .bar]
    set buttons [winfo reqheight .bar.buttons]
    set high [expr {$rest ? $low : $low + $buttons + 7}]
    place .bar.buttons -x 4 -rely 1 -y [expr {-$low - 3}] -anchor sw -relwidth 1 -width -8 -height $buttons
    place .bar.line -x 14 -rely 1 -y [expr {1 - $low}] -anchor sw -relwidth 1 -width -28 -height 1
    set now [motion::size .bar]
    # A window with another size is no growth.
    if {$now ne "" && [lindex $now 0] != $width} { motion::size .bar $width [lindex $now 1] }
    set riding $high
    # The screen places them again after this.
    variable rides {}
    motion::grow .bar $width $high screen::Rides
    return $high
}

# The compass, the zoom buttons, and the button of the boat. `Stand` notes the place
# of one, and nothing moves yet: a page and a report can still give it another. FORM
# says why it stands there. With another FORM it glides, and with the same one it
# follows its place at once, as when the window changes its size. A layout can run in
# the middle of another one, so nothing here is taken away at the end.
proc screen::Stand {w form args} { variable stands; dict set stands $w [list $form "" $args] }
# Another place for a part that stands already, because of FORM
proc screen::Shift {w form args} {
    variable stands
    lassign [dict get $stands $w] first - at
    dict set stands $w [list $first $form [dict merge $at $args]]
}
# The place of a part, noted or real. "" for one that is not on the screen.
proc screen::Where {w} {
    variable stands
    if {[dict exists $stands $w]} { return [lindex [dict get $stands $w] 2] }
    expr {[winfo exists $w] && [winfo manager $w] eq "place" ? [place info $w] : ""}
}
proc screen::Gone {w} {
    variable stands
    if {[dict exists $stands $w]} { dict set stands $w "" } else { place forget $w }
}
proc screen::Stood {} {
    variable stands
    # A finger holds the page or the report, and that part has no new place yet.
    if {[motion::held]} return
    dict for {w stand} $stands {
        if {![winfo exists $w]} continue
        lassign $stand first form at
        if {$at eq ""} { motion::unput $w } else { motion::put $w [list $first $form] -width {} -height {} {*}$at }
    }
}

# The parts above the card go with its upper edge.
proc screen::Ride {} {
    variable riding
    variable compact
    variable rides {}
    if {!$compact} return
    set top [expr {[dict get [place info .bar] -y] - $riding}]
    foreach w {.zoom .follow .scale .picture .credit} {
        if {[winfo manager $w] eq ""} continue
        # A part that still waits for its way there goes with the card too.
        set y [motion::goal $w]
        if {$y <= $top} { lappend rides $w $y }
    }
    Rides
}

proc screen::Rides {} {
    variable riding
    variable rides
    variable compact
    variable opened
    if {!$compact || ![winfo exists .bar]} return
    set off [expr {$riding - [lindex [motion::size .bar] 1]}]
    foreach {w y} $rides { if {[winfo exists $w] && [winfo manager $w] ne "" && ![motion::ride $w $off]} { place $w -y [expr {$y + $off}] } }
    # The buttons go when the edge has covered them.
    if {!$opened && $off == 0} { place forget .bar.buttons; place forget .bar.line }
}

# The label of the picture under the chart. With the scale above the bar, it is in
# the line of the scale, at its right, and its foot is that of the scale. A narrow
# window cuts a long name, so the label covers no more of the chart. A wide one has
# room above the scale for it.
proc screen::Picture {x0 x1 low} {
    variable gap
    variable wide
    if {[.picture cget -text] eq ""} { place forget .picture; return }
    hud::fitpicture
    set need [winfo reqwidth .picture]
    if {[winfo manager .scale] ne ""} {
        set high [winfo reqheight .scale]
        set x [expr {$x0 + [winfo reqwidth .scale] + $gap}]
        set room [expr {$x1 - $::hud::size - $gap - $x}]
        if {!$wide && $need > $room} {
            hud::fitpicture $room
            set need [winfo reqwidth .picture]
            if {$need > $room} hud::fitpicture
        }
        # A finger needs more height than the small scale has.
        if {$need <= $room} { place .picture -x $x -y $low -anchor sw -height [expr {max(44, $high)}]; return }
        incr low [expr {-$high - $gap}]
    }
    place .picture -x $x0 -y $low -anchor sw -height {}
}

# The bar of the scale is longer or shorter at each step of a zoom, and the words
# can keep their length. The label beside it goes along, with no new layout.
proc screen::Beside {width} {
    variable gap
    if {[winfo manager .picture] eq "" || [winfo manager .scale] eq ""} return
    set left [dict get [place info .scale] -x]
    set was [dict get [place info .picture] -x]
    set x [expr {$left + $width + $gap}]
    if {$was == $left || $was == $x} return
    lassign [Room [winfo width .chart] [winfo height .chart]] - - right -
    if {$x + [winfo width .picture] > $right - $::hud::size - $gap} layout else { place .picture -x $x }
}

# The credit of an online chart: above the scale, or above LOW with no scale.
proc screen::Credit {x0 x1 low} {
    variable gap
    variable wide
    if {[.credit cget -text] eq ""} { place forget .credit; return }
    if {[winfo manager .scale] ne ""} { incr low [expr {-[winfo reqheight .scale] - $gap}] }
    if {[winfo manager .picture] ne ""} { set low [expr {min($low, [dict get [place info .picture] -y] - [winfo reqheight .picture] - $gap)}] }
    # The buttons at the right stay free.
    .credit configure -wraplength [expr {max(120, min(360, $x1 - $x0 - $::hud::size - 2 * $gap))}]
    place .credit -x $x0 -y $low -anchor sw
    raise .credit
}
proc screen::Top {part} {
    set at [place info $part]
    set y [dict get $at -y]
    expr {round([dict get $at -anchor] in {sw s se} ? $y - [dict get $at -height] : $y) - 6}
}

# The panel with pages. On a narrow window it is a sheet that covers the
# numbers, as the design has it. On a wide one the numbers stay free: a person who
# sets something still sees the speed and the depth.
proc screen::Page {x0 y0 x1 y1 w h above under} {
    variable wide
    if {[motion::held]} return
    # The keyboard of a phone covers the foot of the window.
    set keys [dict get [insets] keyboard]
    if {$keys} { incr h -$keys; set y1 [expr {$h - 8}]; set above $y1 }
    if {$wide} {
        # At the right, above the buttons that open it, from the top line down to
        # the bar. The compass and the buttons of the right edge stand at its left,
        # so the page covers none of them.
        set width [expr {min($x1 - $x0, [lindex $::page::trail 0 0] eq "Settings" ? 680 : 480)}]
        set top [expr {$under > $y0 + $::hud::size ? $under : $y0}]
        page::Place [expr {$x1 - $width}] $top $width [expr {$above - $top}] 1
        set left [expr {[dict get [place info .page] -x] - 8}]
        foreach part {.compass .zoom .follow} {
            set at [Where $part]
            if {$at eq ""} continue
            if {[dict get $at -anchor] in {ne se} && [dict get $at -x] > $left} {
                if {$left - $::hud::size < $x0 + $::hud::size} { Gone $part } else { Shift $part "page $width" -x $left }
            }
        }
    } else {
        # A part of the chart shows above it. The sheet has the edges of the bar
        # that it comes out of, so it only grows up, and not to the sides.
        # It ends at the bar, so speed, course, and depth stay in sight.
        set top [expr {max($under, $y0 + 40)}]
        set end [expr {$keys ? $y1 : $above}]
        page::Place $x0 $top [expr {$x1 - $x0}] [expr {$end - $top}] 0
        foreach part {.compass .zoom .scale .picture .follow} { Gone $part }
    }
    # The lowest part leaves room for the bar of a phone.
    set low 8
    grid configure .page.view -pady [list 0 [expr {$::page::foot eq "" || $::page::typing ? $low : 0}]]
    if {!$keys} { set ::page::typing 0 }
    if {$::page::foot ne "" && !$::page::typing} { grid configure .page.foot -pady [list 0 $low] }
    Field
    raise .page
    # A page that ends above the bar grows out from behind it.
    if {[winfo manager .bar] ne "" && ![page::covers]} { raise .bar .page }
    if {[winfo exists .alert]} { raise .alert }
    if {[winfo exists .note] && [winfo manager .note] ne ""} { raise .note }
}

# With the keyboard open, a page is less high, and it scrolls to the field that a
# person writes in, with its name. On a very low window the buttons at the foot
# leave their room to it. Enter closes the keyboard, and they are back.
# The page calls this at each new height.
proc screen::Field {} {
    variable seen
    set f [focus]
    if {![dict get [insets] keyboard] || ![string match .page.view.rows.* $f]} { set seen {}; return }
    set row [winfo parent $f]
    set high [winfo height .page.view]
    if {$::page::foot ne "" && $high < [winfo reqheight $row]} {
        set ::page::typing 1
        grid remove .page.foot
    }
    # A person can scroll away from it.
    if {[list $f $high] eq $seen} return
    set seen [list $f $high]
    # In the middle of a change of the height, the rows would not follow.
    after cancel screen::Scroll
    after idle screen::Scroll
}
proc screen::Scroll {} {
    variable seen
    lassign $seen f high
    if {![winfo exists $f]} return
    set row [winfo parent $f]
    set y [winfo y $row]
    flex scroll .page.view 0 [expr {max(0, min($y, $y + [winfo height $row] - $high))}]
}

# With the keyboard open, the panel with the fields goes up until the field with
# the focus shows. Its place must be known before.
proc screen::Above {panel y h} {
    set f [focus]
    set keys [dict get [insets] keyboard]
    if {!$keys || ![string match $panel.* $f]} return
    update idletasks
    set low [expr {[winfo rooty $f] - [winfo rooty $panel] + [winfo height $f] + 12}]
    place $panel -y [expr {min($y, $h - $keys - $low)}]
}

# The numbers and the buttons of the bar. On a large window they stand in one
# line, with the position above the other numbers, or beside them where the window
# has room for it.
proc screen::Bar {free width} {
    variable compact
    variable more
    variable form
    set tight [expr {$free < 900}]
    set beside [expr {!$compact && $free >= 1060}]
    set small [expr {$compact ? [hud::small] : ""}]
    # A drag of the chart with an open report lays out the screen at each step.
    set is [list $compact $tight $beside $more $small [expr {"slim" in [ztk::class .]}] [expr {$compact ? $width : ""}] [expr {[winfo height .] < 480}]]
    if {$is eq $form} return
    set form $is
    set n .bar.numbers
    set b .bar.buttons
    set all {charts source night settings}
    if {$more} { lappend all more } elseif {[winfo exists $b.more]} { grid forget $b.more }
    pack forget $n $b .bar.line
    foreach w [list $b .bar.line .bar.turn] { place forget $w }
    place forget $n.fix
    grid rowconfigure $n 0 -minsize 0
    grid columnconfigure $n {0 1 2 3 4} -weight 0 -uniform "" -minsize 0
    grid configure $n.fix -pady 0
    ztk::class .bar [expr {$compact ? "add" : "remove"}] small
    # Five buttons in one narrow line
    foreach x $all { ztk::class $b.$x [expr {$more ? "add" : "remove"}] five }
    hud::fixform [expr {$beside ? "column" : "line"}]
    # The room of the widest number, so the next one stays in its place
    foreach x {speed course depth} {
        foreach size {wide slim} { ztk::class $n.$x.value [expr {$size in [ztk::class .] ? "add" : "remove"}] $size }
        $n.$x.room configure -width [expr {$tight ? 100 : 112}]
    }
    # Each text begins at the same margin of 16. The position is a button, and
    # its words begin 9 points further in than its edge.
    set gap [expr {$tight ? 14 : 28}]
    grid $n.fix -row 0 -column 0 -columnspan [expr {$beside ? 1 : 3}] -sticky w -padx [list 0 [expr {$beside ? 28 : 0}]]
    set column [expr {$beside ? 1 : 0}]
    foreach x {speed course depth} {
        grid $n.$x -row [expr {$beside ? 0 : 1}] -column $column -sticky w -padx [list [expr {$beside ? 0 : 9}] $gap]
        incr column
    }
    hud::arrange $small
    # The bar has round corners.
    set in [expr {$compact ? 14 : 20}]
    place .bar.work -x $in -y 0 -relwidth 1 -width [expr {-2 * $in}] -height 3
    raise .bar.work
    set column 0
    foreach x $all { grid $b.$x -row 0 -column $column -sticky ew; incr column }
    grid columnconfigure $b {0 1 2 3 4} -weight 0 -uniform ""
    if {$compact} {
        grid columnconfigure $b [lsearch -all $all *] -weight 1 -uniform [expr {"slim" in [ztk::class .] ? "" : "button"}]
        Line $width
        return
    }
    .bar.line configure -width 1 -height 1
    # The room of a wide window goes to each number and to each button.
    foreach x {speed course depth} { grid columnconfigure $n [dict get [grid info $n.$x] -column] -weight 1 -uniform number }
    if {$beside} { grid columnconfigure $n 0 -weight 1 }
    grid columnconfigure $b [lsearch -all $all *] -weight 1 -uniform button
    pack $n -side left -fill x -expand 1 -padx {7 0} -pady [expr {$beside ? 12 : {2 10}}]
    pack .bar.line -side left -fill y -pady 20
    pack $b -side left -fill x -expand 1 -padx 10
    update idletasks
}

# The numbers of a small window, and the button for the rest
proc screen::Line {width} {
    set n .bar.numbers
    set link [expr {[hud::small] eq "link"}]
    set h [winfo height .]
    # One line for the position, the three numbers, and the button. A phone on its
    # side has no height for two, so there the distance is below the position.
    set stack [expr {$width < 695}]
    set one [expr {$width >= ($h < 480 ? 620 : 695)}]
    set first [expr {$stack ? 281 : 356}]
    hud::fixform [expr {$one && $stack ? "stack" : "line"}]
    # The position has the full width above the numbers. It has its place there and
    # no cell, so a longer one moves no number.
    grid rowconfigure $n 0 -minsize 0
    if {$link || $one} { grid $n.fix -row 0 -column 0 -columnspan [expr {$one ? 1 : 4}] -padx 0 -pady [expr {$link ? 0 : $one && $stack ? 2 : 8}] } else {
        grid forget $n.fix
        place $n.fix -x 0 -y 3
        grid rowconfigure $n 0 -minsize [expr {[winfo reqheight $n.fix] + 3}]
    }
    if {!$link} {
        set column $one
        foreach x {speed course depth} { grid $n.$x -row [expr {$one ? 0 : 1}] -column $column -padx [list 9 [expr {$width < 340 || $::hud::aged ? 0 : 2}]]; incr column }
    }
    # Three equal columns, so no number moves another one. Where a third is too
    # little for a speed with its unit, the course gives some of its own: it has none.
    set room [expr {$width - 56 - ($one ? $first : 0)}]
    set parts [expr {$room >= 297 ? {1 1 1} : {99 85 99}}]
    grid columnconfigure $n {0 1 2 3} -weight 1 -uniform "" -minsize 0
    set column $one
    foreach part $parts {
        # An age takes the room that its number needs.
        grid columnconfigure $n $column -minsize [expr {$::hud::aged ? 0 : $room * $part / [tcl::mathop::+ {*}$parts]}]
        incr column
    }
    # The widest text of the position, so the numbers beside it stay.
    if {$one} { grid columnconfigure $n 0 -weight 0 -minsize $first }
    # The room of the button
    grid columnconfigure $n [expr {3 + $one}] -weight 0 -minsize 54
    pack $n -side bottom -fill x
    place .bar.turn -relx 1 -rely 1 -x -4 -y 5 -anchor se
    raise .bar.turn
    update idletasks
}

# The left edge for the report: right of an open page, or "" when the window has
# no room for the two beside each other.
proc screen::beside {} {
    variable edge
    variable gap
    variable wide
    if {!$wide} { return "" }
    # The page stands at the right. A report needs 370 points at its left, beside
    # the menu and the compass. The answer is where that room ends.
    set x [expr {[dict get [place info .page] -x] - $gap}]
    expr {$x - 370 - 2 * ($gap + $::hud::size) - $edge >= 0 ? $x : ""}
}

# The width and the height that a report at the corner X Y can have, with the place
# under the cross free: it ends above it, or in a low window it stands beside it.
proc screen::Half {x y room above} {
    variable clear
    lassign [hud::Middle] cx cy
    set half [expr {$cy - $clear - $y}]
    set beside [expr {$cx - $clear - $x}]
    if {$beside >= 250 && ($half < 240 || $beside >= 330)} { return [list [expr {min($room, $beside)}] [expr {$above - $y}]] }
    list $room $half
}

# The chart makes room for a report. The place that it tells about stays `clear`
# points beyond its edge in each picture: the chart moves with the edge, and moves
# back with it. A chart that a person moved since stays where it is.
#
# The core draws the chart one picture later or more, and says then where the ring
# is. So the report waits for the chart: it is as large as the chart made room.
#
# `touched` is {X Y AXIS CORNER FIRST END FAR}: the place at the start, the axis x or
# y, the corner of the report on it, its size as the line, and that at the end. FAR
# is where the report ends on the other axis, for Aside. The place is first the point
# that was pressed. The line can name a thing that a moved chart has at another point
# by then, so the first word of the core on the ring is the right one.
proc screen::Carry {wide high} {
    variable touched
    variable carried
    variable clear
    variable goal [list $wide $high]
    if {$touched eq ""} { Grown; return }
    variable ring
    if {$ring eq "" && [set ring [Ring]] ne ""} {
        set n [expr {[lindex $touched 2] eq "y"}]
        lset ring $n [expr {[lindex $ring $n] - $carried}]
        set touched [lreplace $touched 0 1 {*}$ring]
    }
    lassign $touched x y axis corner first end
    set size [expr {$axis eq "x" ? $wide : $high}]
    set at [expr {$axis eq "x" ? $x : $y}]
    # A place under the line itself, or near its end, comes out step by step. A
    # report that goes to the right also goes down, and that is the longer way. So
    # there the place is out in the first third.
    set part [expr {$end > $first ? min(1.0, max(0.0, ($axis eq "x" ? 3 : 1) * ($size - $first) / double($end - $first))) : 1.0}]
    set want [expr {[Aside] ? 0 : round(max(0, $corner + $size + $clear - $at) - (1 - $part) * max(0, $corner + $first + $clear - $at))}]
    Pan [expr {$want - $carried}] $axis
    set carried $want
    Grown
}

# 1 when the place needs no room: it is at the right of a report that goes down, or
# below one that goes to the right.
proc screen::Aside {} {
    variable touched
    variable clear
    lassign $touched x y axis - - - far
    expr {($axis eq "x" ? $y : $x) > $far + $clear}
}

proc screen::Ring {} { dict getdef [::lookout::chart pins] report "" }

# The report gets the size that it goes to, less what the chart did not do yet.
proc screen::Grown {} {
    variable goal
    variable touched
    variable carried
    variable ring
    if {$goal eq "" || ![winfo exists .report]} return
    lassign $goal wide high
    if {$touched ne "" && $ring ne "" && [set now [Ring]] ne ""} {
        lassign $touched - - axis corner first end
        set n [expr {$axis eq "y"}]
        set late [expr {max(0, min($carried, round($carried - ([lindex $now $n] - [lindex $ring $n]))))}]
        if {$n} { set high [expr {max(min($first, $high), $high - $late)}] } else {
            set wide [expr {max(min($first, $wide), $wide - $late)}]
            # A ring near the end of the line: the report goes down when it is out.
            variable clear
            if {$wide < $end && [lindex $now 0] < $corner + $wide + $clear && ![Aside]} {
                set top [dict get [place info .report] -y]
                set high [expr {min($high, max([lindex [motion::size .what] 1], round([lindex $now 1]) - $clear - $top))}]
            }
        }
    }
    place .report -width $wide -height $high
}

proc screen::Pan {way axis} {
    if {$way} { ::lookout::chart pan {*}[expr {$axis eq "x" ? [list $way 0] : [list 0 $way]}] }
    # The core says the new place of the ring one picture later.
    if {[winfo exists .mark]} Mark
}

# The same with no edge that moves
proc screen::Uncarry {} {
    variable touched
    variable carried
    if {$touched ne "" && $carried} { Glided [expr {-$carried}] [lindex $touched 2] }
    set carried 0
    set touched {}
    variable goal {}
}

proc screen::Glided {way axis} { if {$way} { motion::slide {*}[expr {$axis eq "x" ? [list $way 0] : [list 0 $way]}] } }

# The report that grows out of the line at the top, whose corner is at X Y. The
# place under the cross stays free, see Half.
proc screen::Under {x y room above} {
    variable gap
    variable clear
    variable touched
    variable carried
    if {[motion::held]} return
    set most [expr {$above - $y}]
    lassign [Half $x $y $room $above] room half
    set axis [expr {$half == $most ? "x" : "y"}]
    # The place needs room between the report and the bar.
    if {$axis eq "y"} { incr most [expr {-2 * $clear}] }
    # As wide as the line, or 370. One that is there keeps its width.
    variable wide
    if {!$wide && $axis eq "y"} {
        # The whole width of a narrow window, so that it shows more of the object.
    } elseif {![winfo exists .report.close] || !$::pick::top || $::pick::wide > $room} {
        set room [expr {min($room, max(370, $::pick::line ? [lindex [motion::size .what] 0] : 0))}]
    } else { set room [expr {max(min($room, 370), $::pick::wide)}] }
    pick::shape 1 $room
    .report.title configure -wraplength [expr {$room - 52}]
    .report.sub configure -wraplength [expr {$room - 28}]
    # Two lines stand where the line has them.
    grid rowconfigure .report 0 -minsize [expr {[winfo reqheight .report.title] > 30 ? 55 : 39}]
    set need [pick::need $room]
    set high [pick::sizes [expr {min($need, max(160, min($half, $most)))}] [expr {min($need, max(160, $most))}]]
    place .report -x $x -y $y -anchor nw -width $room -height $high
    lower .report .bar
    # The compass stands below a report that reaches it, and never beside or under it.
    set at [Where .compass]
    if {$at ne "" && $x + $room > [dict get $at -x] - $::hud::size} {
        set low [expr {$y + $high + $gap}]
        if {$low + $::hud::size > $above} { Gone .compass } else { Shift .compass "report $low" -y $low }
    }
    set new 0
    if {$::pick::touched ne ""} {
        lassign $::pick::touched px py
        set ::pick::touched ""
        set new 1
        set carried 0
        variable ring {}
        variable rests 1
        set touched [list $px $py $axis]
    }
    if {$touched ne ""} {
        lassign [motion::size .what] w0 h0
        if {$w0 eq ""} { lassign {120 40} w0 h0 }
        set touched [list {*}[lrange $touched 0 2] {*}[expr {$axis eq "x" ? [list $x $w0 $room [expr {$y + $high}]] : [list $y $h0 $high [expr {$x + $room}]]}]]
    }
    # The parts at the left edge that it covers
    foreach part {.scale .picture .follow .credit} {
        set at [Where $part]
        if {$at eq "" || [dict get $at -x] >= $x + $room} continue
        if {[dict get $at -y] - [winfo reqheight $part] < $y + $high} { Gone $part }
    }
    motion::in .report line .what
    # A report that fades in, or that was here, moves the chart one time.
    if {$new && $touched ne "" && ![Aside] && ![motion::grows .report]} {
        lassign $touched px py - corner - end
        set carried [expr {max(0, round($corner + $end + $clear - ($axis eq "x" ? $px : $py)))}]
        Glided $carried $axis
    }
    if {![motion::grows .report]} { pick::arrow 1 }
    Mark
}

# The report never covers its object, and all of it is in the window.
proc screen::Report {x0 x1 above first} {
    set h [winfo height .chart]
    variable wide
    variable edge
    variable gap
    if {![pick::shown] || [motion::held]} return
    set aside [expr {$above - $first < 260}]
    set wide_ [expr {$aside ? 520 : 370}]
    pick::shape 0 370
    set wrap 290
    .report.title configure -wraplength $wrap
    .report.sub configure -wraplength [expr {$wrap + 40}]
    pick::form $aside
    set high [expr {min([pick::need $wide_], max(340, $h * .55), $above - $first)}]
    set at [::lookout::chart pins]
    Mark
    lassign [expr {[dict exists $at report] ? [dict get $at report] : [list [expr {($x0 + $x1) / 2}] [expr {$above / 2}]]}] x y
    set space 36
    # At the left of the object, else at its right.
    set left [expr {$x - $space - $wide_}]
    # The menu at the left edge and the buttons at the right one stay free.
    if {[winfo exists .menu]} { incr x0 [expr {$::hud::size + $gap}] }
    if {[page::shown] && [set free [beside]] ne ""} { set x1 [expr {min($x1, $free)}] }
    # The wide form stands beside the scale and "Back to boat", not on them.
    if {$aside} {
        foreach w {.scale .follow} {
            if {[winfo manager $w] ne "" && [winfo x $w] < $x0 + $gap} { set x0 [expr {max($x0, [winfo x $w] + [winfo reqwidth $w] + $gap)}] }
        }
    }
    if {$left < $x0} { set left [expr {$x + $space}] }
    set last [expr {$x1 - $::hud::size - $gap - $wide_}]
    set left [expr {max($x0, min($left, $last))}]
    # With no room at a side, the chart moves one time.
    if {$::pick::touched ne "" && $x > $left - $space && $x < $left + $wide_} { motion::slide [expr {$left - $space - $x}] 0 }
    set ::pick::touched ""
    set top [expr {max($first, min($y - 120, $above - $high))}]
    place .report -x [expr {round($left)}] -y [expr {round($top)}] -anchor nw -width $wide_ -height $high
    motion::in .report lift
}

proc screen::Mark {} {
    set at [::lookout::chart pins]
    if {![dict exists $at report]} { place forget .mark; return }
    lassign [dict get $at report] x y
    place .mark -x [expr {round($x)}] -y [expr {round($y)}] -anchor center -width 56 -height 56
    # Below the panels, and above the chart
    lower .mark .compass
}

# The object moved with the chart.
proc screen::Follow {} {
    variable scaled
    set s [string length [.scale.number cget -text][.scale.band cget -text][.scale.over cget -text]]
    if {$s != $scaled} { set scaled $s; layout }
    # Each picture of a report that moves the chart needs only the ring.
    if {[pick::shown] && $::pick::top && ([motion::grows .report] || [motion::held])} { Mark; Grown; return }
    if {[pick::shown] || [hold::shown]} layout
}

# ---- The rest

proc screen::note {text {bad 0}} {
    # A bad message stays until a person closes it.
    if {!$bad && [motion::here .note] && [winfo manager .note.close] ne ""} return
    # What must stay on the screen is there again after each other message.
    if {$text eq ""} { set text [chart::Warning] }
    if {$text eq ""} { motion::out .note; return }
    if {![motion::here .note]} {
        motion::end .note
        frame .note
        ztk::class .note add card small
        label .note.text -justify left
        button .note.close -image icon-close -width 40 -height 40 -command { motion::out .note; screen::note "" }
        ztk::accessible .note.close -name "Close the message"
        pack .note.text -side left -padx 16 -pady 12
    }
    .note.text configure -text $text
    if {$bad} { pack .note.close -side right -padx {0 6} } else { pack forget .note.close }
    layout
}

proc screen::toggle {} { scheme [expr {[::lookout::mariner get scheme] eq "day" ? "night" : "day"}] }

proc screen::scheme {name} { ::lookout::mariner set scheme $name; Scheme }

# The window has the colors of the picture of the chart, also those of the last
# time, so nothing bright stands beside a dark chart. At dusk it is dark too: a
# white panel would blind a person.
proc screen::Scheme {} {
    variable night [expr {[::lookout::mariner shown] ne "day"}]
    ztk::class . [expr {$night ? "add" : "remove"}] night
    # The menus and the dialogs of the system follow.
    ztk::style scheme [expr {$night ? "dark" : "light"}]
    set other [expr {$night ? "day" : "night"}]
    .bar.buttons.night configure -image icon-$other -text [string totitle $other]
}
