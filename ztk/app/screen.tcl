# The chart screen: the chart, and the place of each part above it.
#
#   screen::open              makes the window
#   screen::layout            places the parts again
#   screen::note TEXT ?BAD?   a line at the top, or none for an empty TEXT
#   screen::scheme day|night
#
# The bar at the foot has the position, the numbers that a person chose, and the buttons,
# with the settings always at its right end. A person moves all the others (hud/sides.tcl).
# The settings open right on it, at the right. It has the whole width of the window, and it never gets smaller
# or goes away: a person reads it with no press. In a window of 680 points or more all
# stands in one line. On a phone the position stands in the line at the foot.
#
# All is in the bar, also the buttons for the zoom as one of the numbers, and what the
# app says (app/hud/strip.tcl). So only the scale stands on the chart. It is the same bar in
# each window, and only the width and the height say how much of it has room.
#
# A window below 800 points is narrow: a report is a sheet above the bar. Else it is
# wide. A window below 600 points has no plus and minus, as two fingers do that. A person
# can put them into the bar, and also take them out of it.
#
# The chart fills the window, also behind the notch and the bars of a phone. All
# parts above it stay clear of those.

namespace eval screen {
    # The least width of a bar with one line, and of the position in it
    variable single 680
    # From the border of a panel to what is in it, left and right. With the border of 1 it
    # is 20 for the eye. The other gaps: 4 inside one thing, 8 to what belongs to it, 16
    # from words to a button, 24 to the next group. Letters have some air of their own.
    variable inside 19
    variable place 206
    # The places of the parts at the right edge, while a layout runs (Stand)
    variable stands {}
    # The foot of the scale, or "" while the chart has none
    variable under_scale ""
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
    # 1 when the scale has its place
    variable scaled 0
    # How much of the foot of the chart the bar covers, as the core knows it
    variable covers 0
    # 1 for a small window
    variable compact 0
    # The column of the rule after the last number
    variable tail 0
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
    hud::follow .follow screen::layout
    hud::scale .scale
    hud::picture .picture screen::layout
    frame .bar
    ztk::class .bar add card
    # The form that the bar has now
    variable form ""
    # The field that the page scrolled to, and the height for it
    variable seen {}
    hud::work .bar.work
    # It lies on the edge of the bar and has no press of its own.
    foreach w {.bar.work .bar.work.done} { bind $w <ButtonRelease-1> {screen::Edge [expr {%X - [winfo rootx .chart]}] [expr {%Y - [winfo rooty .chart]}] touch} }
    set ::chart::seen 0
    hud::strip .bar.strip
    frame .bar.numbers
    foreach class {clear numbers} { ztk::class .bar.numbers add $class }
    hud::numbers .bar.numbers
    hud::fix .bar.fix
    choose::cell .bar.chart
    scales::part .bar.scale
    ships::part .bar.ships
    hud::top .top goto::place
    hud::what .what aim::open screen::layout
    set ::hud::changed screen::layout
    button .bar.turn -image icon-settings -text Settings -command screen::Settings
    ztk::class .bar.turn add end
    ztk::accessible .bar.turn -name Settings
    button .bar.goto -image icon-find -text "Go to" -command goto::Pressed
    ztk::class .bar.goto add end
    ztk::accessible .bar.goto -name "Go to a place"

    # The rule of Jeremy: a tap of a finger moves the chart until the place is under
    # the cross. A click of a mouse does not. It has the menu.
    bind .chart <<ChartTap>> {+screen::Tap %x %y %d}
    tip::open
    pointer::open
    set ::hud::names aim::look
    bind .chart <<ChartMenu>> {+screen::Hold %x %y %d}

    # A press on another part closes the card of a resting finger. The chart does
    # it by itself.
    bind . <Button-1> {+if {[hold::shown] && ![string match .hold* %W] && ![string match .chart* %W]} hold::close}
    bind . <Button-1> {+if {[turn::shown] && ![string match .turn* %W] && ![string match .compass %W]} turn::close}
    bind . <Button-1> {+if {[change::shown] && ![string match .edit* %W]} change::shut}
    bind . <Button-1> {+change::Down %W %X %Y}
    bind . <B1-Motion> {+change::Drag %X %Y}
    bind . <ButtonRelease-1> {+change::Up}
    foreach button [expr {[tk windowingsystem] eq "aqua" ? {<Button-2> <Control-Button-1>} : "<Button-3>"}] { bind . $button {+change::Right %W %X} }
    bind . <Escape> screen::Escape
    tkdnd::drop_target register . DND_Files
    bind . <<DropEnter>> {screen::note "Drop to add to your charts"}
    bind . <<DropLeave>> {screen::note ""}
    bind . <<Drop:DND_Files>> {chart::Dropped %D}
    # A file that another app opens in this one, such as the Finder or a mail
    bind . <<OpenFile>> {chart::Dropped [list %d]}
    commands::keys .
    menu::open
    # The item in the menu of a Mac
    if {[tk windowingsystem] eq "aqua"} { proc ::tk::mac::ShowPreferences {} { page::open Settings } }
    alarm::watch screen::layout
    noaa::start
    looks::start
    online::credit .credit
    online::start
    ready::watch
    foreach {key steps} {plus 1 equal 1 KP_Add 1 minus -1 KP_Subtract -1} { bind . <Key-$key> [list screen::Key %W [list hud::Zoom $steps]] }
    foreach {key step} {Down 1 Up -1} { bind . <Key-$key> [list screen::Key %W [list screen::Object $step]] }
    bind .chart <Configure> {+screen::layout}
    bind .chart <<ChartMoved>> {+screen::Moved}
    bind .chart <<ChartTouch>> {+ripple::touch %x %y}
    bind . <<Insets>> {+screen::layout}
    bind . <FocusIn> {+if {[string match .page.* %W] || [string match .goto.* %W]} screen::layout}
    app::on . <<LookoutView>> screen::Follow
    app::on . <<LookoutChart>> chart::State
    app::on . <<LookoutView>> chart::Behind
    app::on . <<LookoutView>> chart::Elsewhere
    app::on . <<LookoutBoat>> chart::Aboard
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

# The button of the settings. The page rises above it, and a second press closes it. What
# else is open goes.
proc screen::Settings {} {
    if {[lindex [page::Shown] 0 0] eq "Settings" && [page::shown]} { page::close; return }
    motion::end .page
    page::open Settings
}

# One press closes one thing: the panel, then the report below it. A message of
# a fault is last, because a person has to read it.
proc screen::Escape {} {
    if {[hold::shown]} { hold::close; return }
    if {[turn::shown]} { turn::close; return }
    if {[change::shown]} { change::shut; return }
    if {[change::on]} change::done elseif {[motion::here .goto]} goto::close elseif {[page::at] ne ""} page::back elseif {[pick::shown]} pick::close elseif {[winfo exists .note.close] && [winfo manager .note.close] ne ""} { .note.close invoke }
}

# A person who moves on with the cross is done with the report that it opened.
proc screen::Moved {} {
    variable touched {}
    variable rests 0
    if {$::pick::homing} { motion::end .report }
    hold::close
    # Beside a chart with room of its own a page stays: a person sets the depths there
    # and looks at the chart. Where it leaves no such room it goes, as the menu does.
    if {[page::shown] && [beside] eq ""} page::close
    if {[here::shown]} goto::close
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
    if {[change::on]} { change::done; return }
    if {[here::shown] || [goto::shown]} { goto::close; return }
    if {[Edge $x $y $kind]} return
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

# The parts at the edge of the bar are low, so a tap on the chart right above them is theirs
# too. The place for the scale is 120 points wide and 44 high. A drag that begins there
# moves the chart.
proc screen::Edge {x y kind} {
    set low [expr {[winfo rooty .bar] - [winfo rooty .chart]}]
    if {$y >= $low - 8 && $kind eq "touch" && [winfo manager .bar.line] ne "" && [hud::Said] eq ""} {
        foreach id [hud::uppers] {
            set from [expr {[winfo rootx .bar.$id] - [winfo rootx .chart]}]
            if {$x >= $from && $x < $from + [winfo width .bar.$id]} {
                # The button in the cell of the chart has the edge above it.
                if {$id ne "chart" || ![choose::Above [expr {$x + [winfo rootx .chart]}]]} { hud::upper $id Pressed }
                return 1
            }
        }
    }
    set left [expr {[winfo rootx .scale] - [winfo rootx .chart]}]
    if {$y < $low - 44 || [winfo manager .scale] ne "place" || $x < $left - 6 || $x > $left + max(120, [winfo width .scale])} { return 0 }
    commands::run scale
    return 1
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

# 1 on a phone, and on a window as low as that of a screen of 7 inches: the pages have
# all of it.
# Only one sheet of the bar is open. The sheet W opens, and each other one goes down.
proc screen::Alone {w} {
    foreach {part close} {.page page::close .goto goto::close .turn turn::close .edit change::shut} {
        if {$part ne $w && [motion::here $part]} $close
    }
}
proc screen::small {} { variable wide; expr {!$wide || [winfo height .] < 600} }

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
    # The page of a computer that cannot draw covers the window until the end.
    if {[winfo exists .nodraw]} return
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
    if {![winfo exists .alert] || [lindex $kept 0] ne [list $w $h $::letters::now]} { set kept [list [list $w $h $::letters::now] 0 0] }
    lrange $kept 1 2
}

proc screen::Place {} {
    variable wide
    variable edge
    variable gap
    variable compact
    if {![winfo exists .chart]} return
    set w [winfo width .chart]
    set h [winfo height .chart]
    if {$w < 2} return
    set free [expr {$w - [dict get [insets] left] - [dict get [insets] right]}]
    set edge 6
    set gap 6
    lassign [Room $w $h] x0 y0 x1 y1
    set wide [expr {$free >= 800 || ($h < 480 && $x1 - $x0 >= 720)}]
    ztk::class . [expr {$wide ? "add" : "remove"}] wide
    ztk::class . [expr {$w < 380 ? "add" : "remove"}] slim
    set compact [expr {!$wide || $h <= 600}]
    set rest $compact
    set center [expr {($x0 + $x1) / 2}]
    set ::hud::zooms $wide
    set ::hud::busy [expr {[aim::shows] || $::pick::homing}]
    set ::hud::keeps [expr {[aim::shows] || $::pick::homing}]
    set ::hud::still [expr {$rest ? 4000 : 0}]
    Bar [expr {$x1 - $x0}] $h
    Inbar
    variable single
    set high [High]
    motion::put .bar 0 -x $x0 -y $y1 -anchor sw -width [expr {$x1 - $x0}] -height $high
    # The bar has the whole width, and the other parts stand above it.
    set above [expr {$y1 - $high - $gap}]
    # The boat that the chart follows stands above the bar.
    variable covers
    if {$covers != $h - $y1 + $high} { set covers [expr {$h - $y1 + $high}]; ::lookout::chart foot $covers }
    set right $above
    # The scale is on the chart, and all other parts stand above it. Only the page
    # of a phone lies on it.
    set lift 0
    variable under_scale ""
    if {[hud::said number] ne ""} {
        variable under_scale [expr {$above + 2}]
        set lift [winfo reqheight .scale]
        incr above -$lift
    }
    set left $above

    # The parts of the right edge get their places here, and a page or a report below
    # changes them. Stood brings them there, when the last place is known.
    variable stands {}
    set next $right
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
    # On a page that has all of a small window it leaves the title and the cross free.
    set head [expr {$covered && [page::Large] ? [winfo reqheight .page.top] + $gap : 0}]
    set first [expr {$covered ? $y0 + $head : $y0 + $gap + ($named > $::hud::size ? ($::hud::size - 40) / 2 + $named : $::hud::size)}]
    set middle [expr {$x1 - $x0}]
    set across [expr {min(620, $middle)}]
    # At the foot it stands above the parts that are in its way. An open page of a
    # narrow window covers the chart, so nothing is under the place at the top.
    set foot [expr {$covered ? 0 : $above}]
    foreach part .picture {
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
    if {!$covered && [winfo exists .alert]} { set kept [list [list $w $h $::letters::now] $named [expr {$tight || $small}]] }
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
        foreach part {.picture .credit} {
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
        set tall [winfo reqheight .note]
        if {$top + $tall > $limit} { place forget .note } else {
            place .note -x $center -y $top -anchor n -width [expr {$wide ? {} : $x1 - $x0}]
            incr top [expr {$tall + $gap}]
        }
    }
    # The panel that a person opened lies on the others, below an alarm.
    set one_ [expr {!$::hud::narrow}]
    # What stands on the bar stands above an alarm at the foot, and never on it.
    set onbar [expr {[alarm::low] ? [alarm::upper] - $gap : $y1 - $high}]
    foreach panel .goto {
        if {![motion::here $panel]} continue
        set room [expr {min([letters::huge] ? 520 : 400, $x1 - $x0)}]
        foreach part {sub state how fit copy send} { if {[winfo exists $panel.$part]} { $panel.$part configure -wraplength [expr {$room - 40}] } }
        # The panel of the position stands above the position that opened it.
        if {[here::shown]} {
            $panel.title configure -wraplength [expr {$room - 68 - [winfo reqwidth $panel.close]}]
            # Large text on the smallest phone
            app::class $panel.at [expr {[winfo reqwidth $panel.at] > $room - 40 ? "add" : "remove"}] slim
            letters::whole $panel.at [expr {$room - 40}] 27 bold \n
            # Without its picture the word has the room.
            $panel.do.copy configure -image [expr {[letters::huge] ? "" : "icon-copy"}] -compound [expr {[letters::huge] ? "none" : "left"}]
            foreach b [winfo children $panel.do] { letters::whole $b [expr {($room - 48) / 2 - 6}] 17 }
            place $panel -x $x0 -y [expr {[letters::huge] ? $y1 : $above}] -anchor sw -width $room
        } elseif {$::goto::bar ne ""} {
            # On the bar, above the part that opened it
            set width [expr {min([letters::huge] ? 520 : 380, $x1 - $x0)}]
            foreach part {sub copy send fit} { if {[winfo exists $panel.$part]} { $panel.$part configure -justify left -wraplength [expr {$width - 44}] } }
            update idletasks
            set y [expr {max($y0, $onbar - [winfo reqheight $panel])}]
            place $panel -x [expr {$one_ && [winfo ismapped $::goto::bar] ? max($x0, min($x1 - $width, [winfo rootx $::goto::bar] - [winfo rootx .])) : $x0}] -y $y -anchor nw -width $width -height {}
            Above $panel $y $h
        } elseif {[choose::shown] || [facts::shown]} {
            # The choice of the chart stands on the bar, over its cell. On a phone it has the whole width.
            set room [expr {$wide ? $room : $x1 - $x0}]
            if {[facts::shown]} { facts::wrap $room } else {
                # With large text on a small phone the short word leaves room for the title.
                $panel.title configure -wraplength 0
                foreach word {"All charts" All} {
                    $panel.all configure -text $word
                    if {[winfo reqwidth $panel.title] + [winfo reqwidth $panel.all] <= $room - 115} break
                }
                $panel.title configure -wraplength [expr {max(60, $room - 115 - [winfo reqwidth $panel.all])}]
                if {[winfo exists $panel.chart]} { $panel.chart configure -wraplength [expr {$room - 64}] }
                if {[winfo exists $panel.set]} { foreach l {name sub} { $panel.set.$l configure -wraplength [expr {$room - 60 - [winfo reqwidth $panel.set.c]}] } }
                choose::Low 0
                update idletasks
                foreach step {1 2} {
                    if {[winfo reqheight $panel] <= $onbar - $under} break
                    choose::Low $step
                    update idletasks
                }
            }
            # The bar can still move its cells until here.
            update idletasks
            set x [expr {[winfo rootx .bar.chart] - [winfo rootx .]}]
            place $panel -height [expr {[facts::shown] ? min([winfo reqheight $panel], $onbar - $under) : ""}] -x [expr {$wide && [winfo manager .bar.chart] ne "" ? max($x0, min($x, $x1 - $room)) : $x0}] -y $onbar -anchor sw -width $room
        } else {
            place $panel -x $center -y $under -anchor n -width $room -height {}
            Above $panel $under $h
        }
        # What stands on the bar rises out of it. The scale opens at the top, from the chart.
        if {[here::shown] || $::goto::bar ne "" || [choose::shown] || [facts::shown]} { motion::rise $panel }
        raise $panel
        if {[winfo exists .alert]} { raise .alert }
    }
    hud::cross .chart -top [expr {$rest ? ($top > $first ? $top : $y0) : max($top, $y0 + $::hud::size)}] -bottom [expr {$h - $above - $lift}]
    # The bar at the top (hud/top.tcl): in the middle, above the cross, and in a narrow
    # window from edge to edge. The report opens out of it.
    set room [expr {$wide ? min(480, $x1 - $x0) : $x1 - $x0}]
    set line [list [expr {$wide ? round($center - $room / 2.0) : $x0}] $y0]
    # A low window has no room for a report above the cross. There the bar stands at the
    # left, and it is no wider than the report beside the cross.
    if {$wide && [lindex [Half {*}$line $room $above] 1] < 240} { set line [list $x0 $y0] }
    lassign [Half {*}$line $room $above] room
    set barred [expr {!$covered && $y0 + $::hud::size <= $limit}]
    # It is away while a person only sails, and beside a page.
    set full [expr {$barred && ![page::shown] && ($::hud::shown || ([pick::shown] ? !$wide || $::pick::line : [winfo exists .report] && $::pick::top))}]
    if {[page::shown] || [pick::shown]} hold::close
    hold::stand $x0 $y0 $x1 $above
    if {[page::shown]} { Page $x0 $y0 $x1 $y1 $w $h [expr {[alarm::low] ? $above : $y1 - $high}] $under }
    Scale $x0
    # A report on its way back is the line until its end.
    # The words of the app are in the bar at the foot, also beside a page: charts can
    # get ready while a person types the draft of the boat, and the count says so.
    if {![hud::says] || [hud::called] eq "" || !$barred || [pick::shown] || [page::shown] || ([winfo exists .report] && $::pick::top)} { place forget .what } else {
        set ::hud::topedge $y0
        lassign [hud::whatsize $room] wide_ high_
        # One line stands in the middle of the bar, and more begin at its upper edge.
        place .what -x [lindex $line 0] -y [hud::whattop] -anchor nw -width $wide_ -height $high_
    }
    # A report never lies on an alarm or on a message.
    set whole $room
    set corner [lindex $line 0]
    if {$top > $first} { lset line 1 $top }
    if {[pick::shown] && (!$wide || ($::pick::line && ![page::shown]))} { Under {*}$line $room $above } else {
        Report $x0 $x1 $above [expr {$top > $first ? $top : $base}]
    }
    # What covers the foot of the chart does not cover the credit.
    foreach part .page {
        if {![motion::here $part] || [winfo manager $part] eq ""} continue
        if {$wide && $part eq ".page"} { lassign [Beyond] from to; Credit [expr {max($x0, $from)}] [expr {min($x1, $to)}] $above } elseif {!$wide} { Credit $x0 $x1 [Top $part] }
    }
    hud::Lit [expr {[goto::shown] && $::goto::bar eq ".bar.fix"}]
    app::class .bar.goto [expr {[goto::shown] && $::goto::bar eq ".bar.goto" ? "add" : "remove"}] on
    choose::Lit [choose::shown]
    scales::Lit [scales::shown]
    ships::Lit [expr {[page::shown] && [lindex $::page::trail 0 0] eq "Table"}]
    app::class .bar.turn [expr {[page::shown] && [lindex $::page::trail 0 0] eq "Settings" ? "add" : "remove"}] on
    Stood
    if {!$full} hud::away else {
        hud::stand $corner $y0 [expr {$corner + $whole}] [expr {[pick::shown] ? 0 : [hud::whathigh]}]
    }
    turn::stand $x0 $x1 [expr {$y1 - $high}]
    change::stand $x0 $x1 $onbar
    change::Place $x0 $x1 $above
    motion::shown [lmap w {.picture .top .note .credit} { if {![Placed $w]} continue; set w }]
    if {[winfo exists .start]} { start::Place $x0 $y0 $x1 $y1 }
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
    expr {[Placed $w] ? [place info $w] : ""}
}
# 1 for a part on the chart, and 0 for one in the bar.
proc screen::Placed {w} { expr {[winfo exists $w] && [winfo manager $w] eq "place"} }
proc screen::Gone {w} {
    variable stands
    if {[dict exists $stands $w]} { dict set stands $w "" } elseif {[Placed $w]} { place forget $w }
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

# The label of the picture under the chart, above the bar at its left edge
proc screen::Picture {x0 x1 low} {
    variable gap
    if {[.picture cget -text] eq ""} { place forget .picture; return }
    # A long name leaves the right edge free.
    hud::fitpicture [expr {$x1 - $x0 - $::hud::size - $gap}]
    place .picture -x $x0 -y $low -anchor sw -height {}
}

# The credit of an online chart: above LOW, or above the label of the picture.
proc screen::Credit {x0 x1 low} {
    variable gap
    # A page that has all of a small window leaves no chart to say the credit of.
    if {[.credit cget -text] eq "" || ([page::shown] && [page::Large])} { place forget .credit; return }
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

# The panel with pages. It ends at the bar in each window, so a person who sets something
# still sees the speed and the depth. Only where less than 200 points stay above the bar,
# and with the keyboard of a phone, it goes over it.
proc screen::Page {x0 y0 x1 y1 w h above under} {
    variable wide
    variable gap
    if {[motion::held]} return
    # The keyboard of a phone covers the foot of the window.
    set keys [dict get [insets] keyboard]
    if {$keys} { incr h -$keys; set y1 [expr {$h - 8}]; set above $y1 }
    if {$wide} {
        # The settings stand at the right, above their button, and another page above the part
        # that opened it, else at the left.
        # With the largest text a low window has no room to read above the bar, so the page goes over it. The settings have a list
        # beside them, and leave 360 points of the chart where they can.
        set width [expr {min($x1 - $x0, [lindex $::page::trail 0 0] eq "Settings" ? max(680, min(820, $x1 - $x0 - 360)) : 480)}]
        set top [expr {$under > $y0 + $::hud::size ? $under : $y0}]
        # A page that needs the room has all of a low window.
        if {[page::Large]} { page::Place $x0 $y0 [expr {$x1 - $x0}] [expr {[Foot $y0 $y1 $above] - $y0}] 1 } else {
            if {[lindex $::page::trail 0 0] eq "Settings"} { set x0 [expr {$x1 - $width}] }
            # The list of the ships stands above their part of the bar, and is no higher than
            # its rows.
            set list [page::Short]
            if {$list} { set x0 [expr {max($x0, min($x1 - 400, [winfo rootx .bar.ships] - [winfo rootx .] - 12))}]; set width [expr {min(400, $x1 - $x0)}] } elseif {$::page::over ne "" && [winfo ismapped $::page::over]} {
                set x0 [expr {max($x0, min($x1 - $width, [winfo rootx $::page::over] - [winfo rootx .]))}]
            }
            page::Place $x0 $top $width [expr {($h < 600 && [letters::huge] ? $y1 : $above) - $top}] 1
        }
        # What stands at the left edge goes, as the page lies there.
        foreach part .picture {
            set at [Where $part]
            if {$at eq "" || [dict get $at -anchor] ne "sw" || ![page::Large] && $x0 > [dict get $at -x] + [winfo reqwidth $part]} continue
            Gone $part
        }
    } else {
        # The sheet has the edges of the bar that it comes out of, so it only grows up,
        # and not to the sides.
        set top [expr {[page::Large] ? $y0 : max($under, $y0 + 40)}]
        set end [expr {$keys ? $y1 : [Foot $top $y1 $above]}]
        page::Place $x0 $top [expr {$x1 - $x0}] [expr {$end - $top}] 0
        foreach part .picture { Gone $part }
    }
    # The lowest part leaves room for the bar of a phone.
    set low 8
    grid configure .page.view -pady [list 0 [expr {$::page::foot eq "" || $::page::typing ? $low : 0}]]
    if {!$keys} { set ::page::typing 0 }
    if {$::page::foot ne "" && !$::page::typing} { grid configure .page.foot -pady [list 0 $low] }
    Field
    raise .page
    # A page that ends above the bar grows out from behind it.
    if {[winfo manager .bar] ne "" && ![page::covers]} { raise .bar .page; Inbar }
    if {[winfo exists .alert]} { raise .alert }
    if {[winfo exists .note] && [winfo manager .note] ne ""} { raise .note }
}

# The lower edge of a page that begins at TOP: the bar at ABOVE, or the window at LOW where
# the bar leaves no room to read
proc screen::Foot {top low above} { expr {$above - $top < ([letters::huge] ? ($::page::foot eq "" ? 320 : 420) : 200) ? $low : $above} }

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
    # When the row is too tall, keep the field in view even if its label scrolls out.
    set line [expr {min($y, $y + [winfo height $row] - $high)}]
    set top [expr {$y + [winfo y $f]}]
    set field [expr {min($top, $top + [winfo height $f] - $high)}]
    flex scroll .page.view 0 [expr {max(0, $line, $field)}]
}

# With the keyboard open, the panel with the fields goes up until the field with
# the focus shows. Its place must be known before.
proc screen::Above {panel y h} {
    set f [focus]
    set keys [dict get [insets] keyboard]
    if {!$keys || ![string match $panel.* $f]} return
    update idletasks
    set low [expr {[winfo rooty $f] - [winfo rooty $panel] + [winfo height $f] + 12}]
    # All of it, where the window has the room, and at least the field
    place $panel -y [expr {min($y, $h - $keys - $low, max(6, $h - $keys - [winfo reqheight $panel]))}]
}

# The position, the numbers, and the button of the settings, each in a cell of one grid, so
# all small words stand on one line and all numbers on another. WIDTH is that of the
# bar, and H the height of the window.
proc screen::Bar {width h} {
    variable form
    variable single
    variable place
    variable wide
    variable tail
    set n .bar.numbers
    set one [expr {$width >= $single - 12}]
    set low [expr {$h < 480}]
    set slim [expr {"slim" in [ztk::class .]}]
    # Larger text of the system needs more room (`limited` in app/letters.tcl).
    set grown [expr {min(1.25, $::letters::now)}]
    # The settings and the buttons at both sides, each with a rule
    set ::hud::zoomless 0
    lassign [hud::sides [expr {!$one}]] left right
    set ends [expr {13 + ([hud::words] ? $width < 1300 ? 62 : 66 : 44) + [tcl::mathop::+ {*}[lmap id [concat $left $right] { expr {[hud::own $id] + 1} }]]}]
    # The zoom at a side is no cell, and one that a person took out does not come by itself.
    if {$one && "zoom" in [concat $left $right] || "nozoom" in [hud::marks]} { set ::hud::zooms 0 }
    set least [expr {($slim ? 84 : $one && $h < 600 ? 103 : $one ? 116 : 102) * $grown}]
    # The buttons of the boat and of the zoom do not grow.
    set fix [expr {[hud::fixes] || ($one && $::hud::fixed eq "lost")}]
    # The chart comes by itself with the first raster map, and then it stays. In one line two
    # numbers keep their room, such as the speed and the depth.
    # The least room of the position: a longitude from 100 degrees on has one more digit.
    set tight [expr {$::hud::hundred ? 181 : 172}]
    set free [expr {$one ? $width - ($fix ? $tight * $grown : 0) - $ends - [ships::shows] * [hud::across ships] : 0}]
    # The position, the ships, the buttons, and one number are worth more than a zoom at a side.
    # A number with its age is whole in 92 points. A bar with no number needs no room for one.
    if {$one && "zoom" in [concat $left $right]} {
        set mine [hud::chosen]
        set need [expr {($mine ne "" && [hud::Counted $mine] eq "" ? 0 : 92 * $grown) + [tcl::mathop::+ {*}[lmap id $mine { if {$id ni $::hud::moves} continue; hud::own $id }]]}]
        if {$free < $need} {
            set ::hud::zoomless 1
            lassign [hud::sides 0] left right
            set ends [expr {$ends - [hud::own zoom] - 1}]
            set free [expr {$free + [hud::own zoom] + 1}]
        }
    }
    set ::hud::charts [expr {[choose::maps] && (!$one || int(($free - [hud::across chart]) / ($least * .95)) >= 2)}]
    # A small window has no room for the chart that a person put beside the ships and one number.
    set ::hud::nochart [expr {$one && $free - [hud::across chart] < $least}]
    # The scale leaves room for three numbers, or for all that a person chose. One that a person
    # put there needs room beside one number.
    set mine [hud::chosen]
    set keep [expr {"scale" in [hud::marks] ? 1 : $mine eq "" ? 3 : [llength [hud::Counted $mine]]}]
    set over [expr {$free - [choose::shows] * [hud::across chart] - [hud::across scale] - [tcl::mathop::+ {*}[lmap id $mine { hud::own $id }]]}]
    set ::scales::room [expr {$one && $over >= $keep * $least * .95}]
    # The number of a plugin stays, too: the scale does not take the last room of it.
    if {$::scales::room && "scale" ni [hud::marks] && [llength [hud::heard]]} {
        set free [expr {$over - 104 * ($mine eq "" || "zoom" in $mine)}]
        set sent [expr {min([llength [hud::Counted [hud::shows 99]]], int(($free + [hud::across scale]) / $least))}]
        set places [lmap points [list $free [expr {$free + [hud::across scale]}]] { expr {max(0, int($points / (145 * $grown)) - $sent)} }]
        if {[lindex $places 0] < min([lindex $places 1], [llength [hud::heard]])} { set ::scales::room 0 }
    }
    # Beside the ships and the like a small window has less free room at the position and at the numbers.
    set upper [hud::uppers]
    set room [expr {max($place, $tight)}]
    if {$one && $upper ne "" && $width < 1000} { set room $tight; set least [expr {$least * .95}] }
    set rest [expr {$one ? $width - ($fix ? $room * $grown : 0) - $ends : $width - 20}]
    set mine [hud::chosen]
    # The bar has one line and one height. So with many numbers each is narrower, and the last
    # ones wait for a wider window.
    set waits {}
    if {$one && $mine ne ""} {
        set need [expr {[tcl::mathop::+ {*}[lmap id $mine { hud::own $id }]]}]
        foreach id $upper { incr need [expr {int([hud::across $id] + 2)}] }
        set count [llength [hud::Counted $mine]]
        if {$need + $count * $least > $rest} {
            if {$fix && $room > $tight} { set rest [expr {$rest + ($room - $tight) * $grown}]; set room $tight }
            # Less than this cuts the age of a number.
            set small [expr {$least * ($width >= 1000 ? .95 : 1)}]
            while {$need + $count * $small > $rest && [llength $mine] > 1} {
                # One number stays, and so do the buttons.
                set id [lindex [lmap id $mine { if {$id in $::hud::moves || ($count == 1 && $id ni $::hud::others)} continue; set id }] end]
                if {$id eq ""} break
                set mine [lsearch -all -inline -exact -not $mine $id]
                set waits [linsert $waits 0 $id]
                if {[hud::own $id]} { incr need -[hud::own $id] } else { incr count -1 }
            }
            set least [expr {min($least, max($small, floor(($rest - $need) / max(1, $count))))}]
        }
    }
    set ::hud::waits $waits
    set zoom [expr {$mine eq "" ? $::hud::zooms : "zoom" in $mine}]
    # A second number is worth more than the buttons for the zoom, when nobody chose.
    if {$one} { foreach id $upper { set rest [expr {$rest - int([hud::across $id] + 2)}] } }
    if {$one && $upper ne "" && $zoom && $mine eq "" && ($rest - 104) / $least < 2} { set zoom 0; set ::hud::zooms 0 }
    if {$one && $zoom} { set rest [expr {$rest - 104}] }
    # The parts with no number, but for the zoom, which can come by itself
    set own [lmap id $mine { if {$id eq "zoom" || ![hud::own $id]} continue; set id }]
    if {$one} { foreach id $own { set rest [expr {$rest - [hud::own $id]}] } }
    set most [expr {max(1, int($rest / $least))}]
    set ids [expr {$mine ne "" ? $mine : [hud::shows [expr {$one ? $most : max(3, $most)}]]}]
    # A narrow window has the zoom only as a cell, and the other buttons only at the foot.
    if {!$one} {
        set ids [lmap id $ids { if {$id in $::hud::moves} continue; set id }]
        if {$mine ne "" && "zoom" ni $ids && ("l-zoom" in [hud::marks] || "r-zoom" in [hud::marks])} { lappend ids zoom }
    }
    # The numbers of plugins get the room that those of the boat leave, and more of it each,
    # as the name of the plugin stands there too.
    set others [hud::others [expr {$one ? int($rest / (145 * $grown)) - [llength [hud::Counted $ids]] : 0}]]
    # A drag of the chart with an open report lays out the screen at each step.
    set is [list $width $one $low $slim $ids $grown $wide $fix $upper $others $left $right [hud::words] $tight]
    if {$is eq $form} return
    set form $is
    set bare [hud::bare]
    # A number that comes by itself leaves the tray.
    if {$ids ne $::hud::cells && [change::on]} { after idle change::Fill }
    after idle hud::Picture
    set ::hud::cells $ids
    if {[hud::bare] != $bare} hud::Fix
    foreach w [grid slaves $n] { grid forget $w }
    foreach w {.bar.fix .bar.line.mid .bar.turn .bar.goto .follow .compass} { if {[winfo manager $w] in {pack grid}} { [winfo manager $w] forget $w } }
    foreach w [winfo children .bar.strip] { if {[string match .bar.strip.r-* $w]} { destroy $w } }
    foreach id [dict keys $::hud::upper] { if {[winfo manager .bar.$id] ne ""} { [winfo manager .bar.$id] forget .bar.$id } }
    hud::Narrows [expr {!$one}]
    foreach w [winfo children $n] { if {[string match $n.rule* $w]} { destroy $w } }
    for {set i 0} {$i < 60} {incr i} { grid columnconfigure $n $i -weight 0 -uniform "" -minsize 0 }
    # Before the buttons at the end
    set last [llength $ids]
    while {$last && [lindex $ids $last-1] in $::hud::others} { incr last -1 }
    set ids [linsert $ids $last {*}$others]
    set numbers [hud::Counted $ids]
    # In one line the parts with no number have their own width, and in more lines they
    # stand in a cell as the others do.
    set apart [expr {$one && [llength $numbers] <= $most ? $zoom + [llength $own] : 0}]
    set across [expr {max(1, min([llength $ids], $one ? $most + $apart : max(2, $most)))}]
    set lines [expr {max(1, ([llength $ids] + $across - 1) / $across)}]
    # The numbers are as high as the position, where their cells have the room.
    set even [expr {$one && $lines == 1}]
    set tall [expr {$even && $rest / max(1, $across - $apart) >= 126 * $grown}]
    foreach w [list $n {*}[lmap id $numbers { set _ $n.$id.value }] .bar.fix.text .bar.fix.high .bar.ships.text .bar.chart.value .bar.scale.text] {
        foreach {class on} [list large [expr {!$one}] low $low slim $slim tall $tall] { app::class $w [expr {$on ? "add" : "remove"}] $class }
    }
    set y [expr {$one && ![hud::words] ? 3 : $low ? 5 : $h < 600 || $one ? 6 : 8}]
    set aside [expr {!$one ? {10 0} : [hud::words] ? {13 5} : {10 2}}]
    # The cells begin at column 1 beside the position, or at column 0 above it. Between
    # two of them stands a rule.
    # The buttons at the left and their rules are the first columns, then comes the position.
    set at [expr {2 * [llength $left]}]
    set begin [expr {$one ? $at + 2 + 2 * [llength $upper] : 1}]
    # With no number the free room is before the zoom and the like, so they stand beside the
    # buttons at the right.
    set gap [expr {$one && $upper ne "" && $ids ne "" && ![llength $numbers] ? $begin : ""}]
    if {$gap ne ""} { incr begin 2 }
    set i 0
    foreach id $ids {
        set column [expr {$begin + 2 * ($i % $across)}]
        set row [expr {$i / $across}]
        if {$id eq "zoom"} {
            grid $n.zoom -row $row -column $column -padx {4 0} -pady [expr {$even ? 0 : [list $y 0]}]
        } elseif {$id in $::hud::moves} {
            grid [hud::act $id] -in $n -row $row -column $column -sticky ns
        } elseif {$id eq "light"} {
            grid $n.light -row $row -column $column -sticky nw -padx $aside -pady [list $y [expr {$even ? 0 : $y - 4}]]
        } else {
            # As high as the position, and in the middle beside it. Smaller ones have their names on
            # the line of all others.
            grid $n.$id -row $row -column $column -sticky [expr {$tall ? "ew" : "new"}] -padx $aside -pady [expr {$tall ? 0 : $even ? [list $y 0] : [list $y [expr {$y - 4}]]}]
        }
        if {$apart && $id in $::hud::others} { grid columnconfigure $n $column -minsize [expr {$id in $::hud::moves ? 0 : [hud::own $id] - 6}] } else { grid columnconfigure $n $column -weight 1 -uniform cell }
        incr i
    }
    if {$ids ne ""} { for {set k [expr {!$one}]} {$k < $across} {incr k} { if {$begin + 2 * $k > 0} { Rule $k [expr {$begin + 2 * $k - 1}] 0 $lines } } }
    # A frame that lost its last child keeps its old size.
    $n configure -height 1
    if {$one} {
        set tail [expr {$begin + 2 * $across - 1}]
        # The free room is never at the right of the buttons, also with no number. Beside the
        # chart or the ships it is an empty column, so no part of them grows with the window.
        if {$gap ne ""} { grid columnconfigure $n $gap -weight 1 } elseif {![llength $numbers]} {
            if {[llength $upper]} { incr tail }
            grid columnconfigure $n [expr {[llength $upper] ? $tail - 1 : $at}] -weight 1
        }
        # In a wide window a line stands below the position, so it is in the middle too.
        if {$fix} {
            grid .bar.fix -in $n -row 0 -column $at -rowspan $lines -sticky nsew
            grid configure .bar.fix.who -padx {12 0} -pady [list $y 0]
            grid configure .bar.fix.far -pady [list $y 0]
            grid configure .bar.fix.text -padx {12 0} -pady [list 0 $y]
            grid columnconfigure $n $at -minsize [expr {int($room * $grown)}]
        }
        set column [expr {$at + 2}]
        foreach id $upper {
            hud::upper $id form 0 $y
            grid .bar.$id -in $n -row 0 -column $column -rowspan $lines -sticky nsew
            grid columnconfigure $n $column -minsize [expr {int([hud::across $id])}]
            if {$fix || $id ne [lindex $upper 0]} { Rule $id [expr {$column - 1}] 0 $lines }
            incr column 2
        }
        # As high as a position in two lines, also when there is none
        grid rowconfigure $n 0 -minsize [hud::Tall $y]
        foreach b {out in} { $n.zoom.$b configure -width 36 }
        hud::Acts
        set column 0
        foreach id $left {
            grid [hud::act $id] -in $n -row 0 -column $column -rowspan $lines -sticky ns -padx 0 -pady 0
            Rule l$id [incr column] 0 $lines
            incr column
        }
        set column $tail
        foreach id $right {
            Rule r$id $column 0 $lines
            grid [hud::act $id] -in $n -row 0 -column [incr column] -rowspan $lines -sticky ns -padx 0 -pady 0
            incr column
        }
        Rule end $column 0 $lines
        grid .bar.turn -in $n -row 0 -column [incr column] -rowspan $lines -sticky ns
    } else {
        grid rowconfigure $n 0 -minsize 0
        set tail [expr {$begin + 2 * $across - 1}]
        # The signs alone, in the line at the foot, with the position between them
        hud::Acts
        foreach b {out in} { $n.zoom.$b configure -width [expr {$slim ? 28 : 36}] }
        foreach {side ids_} [list left $left right [concat [lreverse [concat $right turn]]]] {
            foreach id $ids_ {
                pack [expr {$id eq "turn" ? ".bar.turn" : [hud::act $id]}] -in .bar.strip -side $side -fill y
                set r [frame .bar.strip.r-$id -width 1]
                ztk::class $r add rule
                pack $r -side $side -fill y
            }
        }
        # Two of them share the line, with a rule between them.
        pack propagate .bar.line 0
        # The button for a raster map needs the room of a finger, also with a warning above it.
        .bar.line configure -height [expr {"chart" in $upper && ([choose::maps] || [hud::pictures] ne "") ? 44 : 36}]
        foreach id $upper {
            hud::upper $id form 1
            if {$id ne [lindex $upper 0]} { pack .bar.line.mid -side left -fill y }
            pack .bar.$id -in .bar.line -side left -fill both -expand 1
        }
        if {$fix} { pack .bar.fix -in .bar.strip -side right -fill both -expand 1 }
    }
    pack configure .bar.strip.rule -padx 0
    hud::Needle
    foreach w {.follow .bar.turn .bar.goto .compass} { app::class $w [expr {$one ? "remove" : "add"}] foot }
    raise .bar.turn
    pack $n -fill x
    hud::Words
    if {$one} { place forget .bar.strip } else { place .bar.strip -x 0 -rely 1 -relwidth 1 -height [hud::Foot] -anchor sw }
    raise .bar.strip
    raise .bar.words
    raise .bar.lost
    raise .bar.fix
    foreach id $upper { raise .bar.$id }
    raise .bar.turn
    raise .bar.goto
    # The bar has round corners.
    place .bar.work -x 6 -y 0 -relwidth 1 -width -12 -height 3
    raise .bar.work
    update idletasks
    foreach id $numbers { hud::Fit $n.$id }
    foreach id $upper { hud::upper $id Fit }
    choose::Fit
}

# The parts that stand in the bar lie above it, also when the bar comes above a page.
proc screen::Inbar {} {
    foreach w {.compass .follow} { if {[winfo manager $w] in {grid pack}} { raise $w .bar } }
    hud::Strip
}

# The height of the bar
proc screen::High {} { expr {[hud::Over] + [winfo reqheight .bar.numbers] + [hud::Foot] + 2} }

# The scale stands beside a page of a wide window. The page says the width that it goes to,
# as it can still be on its way. It glides there and back behind the page.
proc screen::Scale {x0} {
    variable wide
    variable gap
    variable under_scale
    if {$under_scale eq ""} return
    lassign [list $x0 ""] x form
    # What has all of a low window lies on the scale.
    if {$wide && [page::shown] && ![page::Large] && [winfo x .page] < $x0 + 130} {
        set x [expr {[winfo x .page] + $::page::across + $gap}]
        set form "page $::page::across"
    }
    motion::put .scale $form -x [expr {$x + 4}] -y $under_scale -anchor sw -width {} -height {}
}

proc screen::Rule {name column row lines} {
    set w .bar.numbers.rule$name
    frame $w -width 1
    ztk::class $w add rule
    grid $w -row $row -column $column -rowspan $lines -sticky ns -pady [expr {$::hud::narrow ? 0 : 10}]
}

# The two edges of the room beside an open page: at its left or at its right, where more is
proc screen::Beyond {} {
    variable gap
    variable edge
    set at [place info .page]
    set x [dict get $at -x]
    set end [expr {$x + [dict get $at -width]}]
    set last [winfo width .chart]
    expr {$x >= $last - $end ? [list $edge [expr {$x - $gap}]] : [list [expr {$end + $gap}] [expr {$last - $edge}]]}
}
# The same for a report, or "" when the window has no room for the two beside each other: it
# needs 370 points, beside the line at the top.
proc screen::beside {} {
    variable gap
    variable wide
    if {!$wide || [page::Large]} { return "" }
    lassign [Beyond] from to
    expr {$from + 370 + $gap + 2 * $::hud::size <= $to ? [list $from $to] : ""}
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
    # A report as wide as the bar only goes down, so there its height counts.
    if {$axis eq "x" && $end <= $first} {
        set low [lindex [motion::size .top] 1]
        set far [expr {[lindex $touched 6] - [dict get [place info .report] -y]}]
        set size [expr {$first + ($far > $low ? min(1.0, ($high - $low) / double($far - $low)) : 1.0)}]
        set end [expr {$first + 1}]
    }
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
            if {($wide < $end || $end <= $first) && [lindex $now 0] < $corner + $wide + $clear && ![Aside]} {
                set top [dict get [place info .report] -y]
                set high [expr {min($high, max([lindex [motion::size .top] 1], round([lindex $now 1]) - $clear - $top))}]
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
    # As wide as the bar. One that is there keeps its width.
    variable wide
    if {!$wide && $axis eq "y"} {
        # The whole width of a narrow window, so that it shows more of the object.
    } elseif {[winfo exists .report.close] && $::pick::top && $::pick::wide <= $room} { set room [expr {max(min($room, 370), $::pick::wide)}] }
    pick::shape 1 $room
    pick::inset 0 0
    .report.title configure -wraplength [expr {$room - $::screen::inside - 39}]
    .report.sub configure -wraplength [expr {$room - 2 * $::screen::inside - 2}]
    # The words stand where the line has them.
    grid rowconfigure .report 0 -minsize [expr {$::hud::size - 1}]
    set need [pick::need $room]
    set high [pick::sizes [expr {min($need, max(160, min($half, $most)))}] [expr {min($need, max(160, $most))}]]
    place .report -x $x -y $y -anchor nw -width $room -height $high
    lower .report .bar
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
        lassign [motion::size .top] w0 h0
        if {$w0 eq ""} { lassign {120 40} w0 h0 }
        set touched [list {*}[lrange $touched 0 2] {*}[expr {$axis eq "x" ? [list $x $w0 $room [expr {$y + $high}]] : [list $y $h0 $high [expr {$x + $room}]]}]]
    }
    # The parts at the left edge that it covers
    foreach part {.picture .follow .credit} {
        set at [Where $part]
        if {$at eq "" || [dict get $at -x] >= $x + $room} continue
        if {[dict get $at -y] - [winfo reqheight $part] < $y + $high} { Gone $part }
    }
    motion::in .report line .top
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
    if {[page::shown] && [set free [beside]] ne ""} { set x0 [expr {max($x0, [lindex $free 0])}]; set x1 [expr {min($x1, [lindex $free 1])}] }
    # The wide form stands beside "Back to boat", not on it.
    if {$aside} {
        foreach w .follow {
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
    lower .mark .top
}

# The object moved with the chart.
proc screen::Follow {} {
    variable scaled
    # Before the first chart there is no scale.
    if {!$scaled && [hud::said number] ne ""} { set scaled 1; layout }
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
        foreach class {card small note} { ztk::class .note add $class }
        label .note.text -justify left
        button .note.close -image icon-close -width 40 -height 40 -command { motion::out .note; screen::note "" }
        ztk::accessible .note.close -name "Close the message"
        pack .note.text -side left -padx $::screen::inside -pady 12
    }
    .note.text configure -text $text
    if {$bad} { pack .note.close -side right -padx {0 6} } else { pack forget .note.close }
    layout
}



proc screen::scheme {name} { ::lookout::mariner set scheme $name; Scheme }

# The window has the colors of the picture of the chart, also those of the last
# time, so nothing bright stands beside a dark chart. At dusk it is dark too: a
# white panel would blind a person.
proc screen::Scheme {} {
    variable night [expr {[::lookout::mariner shown] ne "day"}]
    ztk::class . [expr {$night ? "add" : "remove"}] night
    # The menus and the dialogs of the system follow.
    ztk::style scheme [expr {$night ? "dark" : "light"}]
    online::Dim
}
