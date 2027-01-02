# The choice of the numbers in the bar, by drag and drop.
#
#   change::show         opens it: what is not in the bar stands in a tray above it
#   change::done         ends it
#   change::on           1 while it is open
#   change::menu ID X    the card that a held finger or a right click on the bar opens:
#                        "Edit this bar", and "Remove" for the part ID that was pressed
#   change::shut  change::stand LEFT RIGHT BOTTOM
#
# A drag brings a number into the bar, out of it, or to another place in it. A press
# with no drag does it too: one in the tray goes to the end of the bar, and one in the
# bar goes out. So a person with a key, or with a hand that shakes, can do all of it.
# Each change is kept at once. The position and the ships have one place each, so they are
# only in the bar or out of it. The buttons, such as "Go to", go to each place: to the left
# end, to the right one, and between two numbers (app/hud/sides.tcl).

namespace eval change {
    variable open 0
    # {ID X Y} of the press, 1 when it moves, and the place in the bar below it, or -1
    variable held {}
    variable moves 0
    variable slot -1
    # Where the card "The bar" stands, and the finger that rests
    variable where 0
    variable rest ""
    variable rested 0
    variable from {0 0}
}

proc change::on {} { variable open; expr {$open && [winfo exists .tray]} }

# All that a person can choose, and the part of the bar for one of them
proc change::All {} { concat [Fixed] $::hud::order $::hud::moves }
# Those that have one place
proc change::Fixed {} { concat fix [dict keys $::hud::upper] }
proc change::Part {id} { expr {[hud::act $id] ne "" ? [hud::act $id] : $id in [Fixed] ? ".bar.$id" : ".bar.numbers.$id"} }
# 1 when the bar shows it
proc change::In {id} { expr {$id eq "fix" ? [hud::fixes] : $id eq "scale" ? [scales::wants] : $id in [Fixed] ? [hud::upper $id shows] : $id in [concat [Now] {*}[hud::sides]]} }
# 1 for a button that can stand at a side of the bar now
proc change::Moves {id} { expr {$id in [hud::acts]} }

proc change::show {} {
    variable open 1
    page::close
    if {[pick::shown]} pick::close
    goto::close
    destroy .tray
    frame .tray
    foreach class {card tray} { ztk::class .tray add $class }
    label .tray.title -justify left -anchor w -text "Drag to add, remove, or move"
    ztk::class .tray.title add word
    frame .tray.all
    ztk::class .tray.all add clear
    button .tray.auto -text Automatic -command {change::Keep {}}
    ztk::accessible .tray.auto -name "Lookout chooses what to show"
    button .tray.done -text Done -command change::done
    ztk::class .tray.auto add press chip
    ztk::class .tray.done add main chip
    foreach id [All] {
        button .tray.all.$id -text [hud::title $id] -command [list change::Add $id]
        ztk::class .tray.all.$id add press chip
        bindtags .tray.all.$id [linsert [bindtags .tray.all.$id] 0 ChangeDrag]
        set f [Part $id]
        foreach w [list $f {*}[winfo children $f]] { bindtags $w [linsert [bindtags $w] 0 ChangeDrag] }
        ztk::accessible $f -role button -name "Take [hud::title $id] out of the bar"
        $f configure -takefocus 1
    }
    # A narrow window has the signs alone.
    checkbutton .tray.words -text "Words under the symbols" -command {hud::words $::change::words}
    set ::change::words [hud::words]
    .tray.words configure -variable ::change::words
    grid .tray.all -row 1 -column 0 -columnspan 3 -sticky ew -padx $::screen::inside -pady {0 8}
    grid columnconfigure .tray 0 -weight 1
    Fill
    set ::screen::form ""
    screen::layout
}

proc change::done {} {
    variable open 0
    Drop
    destroy .tray
    foreach id [All] {
        set f [Part $id]
        foreach w [list $f {*}[winfo children $f]] { bindtags $w [lsearch -all -inline -exact -not [bindtags $w] ChangeDrag] }
        app::class $f remove loose
        # The boat and north say more than this in a moment, by their state.
        ztk::accessible $f -role [expr {$id in $::hud::moves ? "button" : ""}] -name [expr {$id in $::hud::moves ? [hud::title $id] : ""}]
        $f configure -takefocus [expr {$id in $::hud::moves}]
    }
    choose::Role
    scales::Role
    # The two others get their names again.
    set ::hud::form ""
    hud::Follow
    hud::Needle
    focus .chart
    screen::layout
}

# ---- The card "The bar"

proc change::shown {} { motion::here .edit }
proc change::menu {id x} {
    variable where $x
    if {[on]} return
    shut
    motion::end .edit
    pick::close
    screen::Alone .edit
    frame .edit
    foreach class {card small docked} { ztk::class .edit add $class }
    label .edit.title -text "The bar"
    ztk::class .edit.title add name
    pack .edit.title -anchor w -padx $::screen::inside -pady {15 8}
    foreach {b text command} [list edit "Edit this bar" change::show \
            {*}[expr {$id ne "" && [In $id] ? [list less "Remove from bar" [list change::Take $id]] : ""}]] {
        button .edit.$b -text $text -anchor w -command "change::shut; $command"
        foreach class {way place} { ztk::class .edit.$b add $class }
        pack .edit.$b -fill x -padx 2 -pady {0 8}
    }
    screen::layout
}
# The name as it stands in the bar
proc change::Short {id} {
    if {[dict exists $::hud::data $id]} { return [lindex [dict get $::hud::data $id] 0] }
    dict get {fix Position chart Chart scale Scale ships AIS light Colors zoom Zoom goto "Go to" boat Boat north North} $id
}
proc change::shut {} { if {[shown]} { motion::out .edit } }
# Above the place of the press, and on the bar
proc change::stand {left right bottom} {
    variable where
    if {![shown]} return
    foreach b {edit less} { if {[winfo exists .edit.$b]} { .edit.$b configure -justify left -wraplength [expr {$right - $left - 40}] } }
    # On a phone a sheet is as wide as the bar.
    set wide [expr {$::screen::wide ? [winfo reqwidth .edit] : $right - $left}]
    place .edit -x [expr {max($left, min($right - $wide, $where - $wide / 2))}] -y $bottom -anchor sw -width $wide -height {}
    raise .edit
    if {[winfo exists .alert]} { raise .alert }
    motion::rise .edit
}

# The part of the bar that has the widget W, or ""
proc change::Of {w} {
    foreach id $::hud::moves { if {$w eq [hud::act $id]} { return $id } }
    expr {[regexp {^\.bar\.(?:numbers\.)?([a-z]+)} $w -> id] && $id in [All] ? $id : ""}
}

# A right click, or a finger that rests on the bar. Its release does nothing more then.
proc change::Right {w x} { if {[string match .bar* $w] || [Of $w] ne ""} { menu [Of $w] [expr {$x - [winfo rootx .]}] } }
proc change::Down {w x y} {
    variable rest
    variable rested 0
    variable from [list $x $y]
    after cancel $rest
    if {![string match .bar* $w] || [on] || [winfo class $w] in {Button TButton}} return
    set rest [after 550 [list change::Rested $w $x]]
}
proc change::Drag {x y} {
    variable rest
    variable from
    if {hypot($x - [lindex $from 0], $y - [lindex $from 1]) > 10} { after cancel $rest }
}
proc change::Up {} { variable rest; after cancel $rest }
proc change::Rested {w x} { variable rested 1; Right $w $x }
# 1 when a press on a part of the bar has its own work
proc change::free {} { variable rested; expr {![on] && !$rested} }

# What the bar shows now, and what a person made of it
proc change::Now {} { return $::hud::cells }
proc change::Keep {ids {marks -}} {
    if {$marks eq "-"} { set marks [expr {$ids eq "" ? "" : [hud::marks]}] }
    # In a narrow window a button from between the numbers is at the foot, and no cell. It keeps
    # its place behind the part that it follows.
    if {$::hud::narrow && $ids ne ""} {
        set last ""
        foreach id [hud::chosen] {
            if {$id in $::hud::moves && $id ni $ids} { set ids [linsert $ids [expr {[lsearch -exact $ids $last] + 1}] $id] }
            if {$id in $ids} { set last $id }
        }
    }
    hud::chosen [concat $ids $marks]
    ships::Look
    after idle change::Fill
}
# AT is the place in the bar. With "end" in a full bar it takes the last place, and with
# "wait" it waits there for a wider window.
proc change::Add {id {at end}} {
    if {$id in [Fixed]} { Mark $id 1; return }
    # A button goes to the right end, and the zoom of a narrow window is a cell.
    if {[Moves $id] && $at in {end wait}} { hud::put $id r; Fill; return }
    if {$id in [concat zoom $::hud::moves]} { hud::free $id }
    set ids [lsearch -all -inline -exact -not [Now] $id]
    set waits [lsearch -all -inline -exact -not $::hud::waits $id]
    if {$at in {end wait}} { Keep [concat $ids $waits $id] } else { Keep [concat [linsert $ids $at $id] $waits] }
    if {$at eq "end"} { after idle [list change::Push $id] }
}
# The layout has said by now whether it waits. Then the last one in the bar waits for it.
proc change::Push {id} {
    if {$id in $::hud::waits} { Keep [concat [lrange [Now] 0 end-1] $id [lindex [Now] end] [lsearch -all -inline -exact -not $::hud::waits $id]] }
}
# 1 when a person chose it and this window has no room for it
proc change::Waits {id} { expr {$id in $::hud::waits || ($id eq "chart" && $::hud::nochart && "chart" in [hud::marks]) || ($id eq "zoom" && $::hud::zoomless) || ($id eq "scale" && "scale" in [hud::marks] && [winfo manager .bar.scale] eq "")} }
proc change::Mark {id on} {
    set marks [lsearch -all -inline -not -regexp [hud::marks] "^(no)?$id$"]
    Keep [hud::chosen] [concat $marks [expr {!$on ? "no$id" : $id eq "fix" ? "" : $id}]]
}
# One number stays: an empty bar would be the choice of the app again.
proc change::Take {id} {
    if {$id in [Fixed]} { Mark $id 0; return }
    if {$id in [concat zoom $::hud::moves]} { hud::put $id ""; Fill; return }
    set ids [lsearch -all -inline -exact -not [concat [Now] $::hud::waits] $id]
    if {[hud::Counted $ids] ne ""} { Keep $ids }
}

proc change::Fill {} {
    if {![on]} return
    set width [expr {[winfo width .chart] - 12 - 18}]
    set x 0
    set row 0
    set column 0
    set lines {}
    foreach id [All] {
        set b .tray.all.$id
        if {[In $id]} { place forget $b; app::class [Part $id] add loose; continue }
        app::class [Part $id] remove loose
        # The short name, where large text has no room for the long one
        $b configure -text [hud::title $id]
        if {[letters::huge] || [winfo reqwidth $b] > $width} { $b configure -text [Short $id] }
        set w [winfo reqwidth $b]
        if {$x && $x + $w > $width} { set x 0; incr row }
        place $b -x $x -y [expr {$row * 54 + 3}]
        incr x [expr {$w + 8}]
        incr column
    }
    if {[on]} { .tray.all configure -height [expr {$column ? ($row + 1) * 54 : 0}] -width 10 }
    screen::layout
}

# Above the bar, from the screen
proc change::Place {x0 x1 above} {
    if {![on]} return
    place .tray -x $x0 -y $above -anchor sw -width [expr {$x1 - $x0}]
    # The words and the two buttons share a line where they have room.
    set one [expr {$x1 - $x0 >= $::screen::single - 12 && ![letters::huge]}]
    .tray.title configure -wraplength [expr {$x1 - $x0 - ($one ? 306 : 40)}]
    grid .tray.title -row 0 -column 0 -columnspan [expr {$one ? 1 : 3}] -sticky ew -padx $::screen::inside -pady {15 8}
    grid .tray.auto -row [expr {$one ? 0 : 2}] -column 1 -sticky e -pady [expr {$one ? 8 : {8 19}}]
    grid .tray.done -row [expr {$one ? 0 : 2}] -column 2 -sticky e -padx [list 8 $::screen::inside] -pady [expr {$one ? 8 : {8 19}}]
    if {$::hud::narrow} { grid remove .tray.words } else { grid .tray.words -row 3 -column 0 -columnspan 3 -sticky w -padx $::screen::inside -pady {0 16} }
    foreach w {.picture .credit} { screen::Gone $w }
    raise .tray
    if {[winfo exists .alert]} { raise .alert }
}

# ---- The drag

proc change::Id {w} {
    if {[regexp {^\.bar\.([a-z]+)} $w -> id] && $id in [Fixed]} { return $id }
    foreach id $::hud::moves { if {$w eq [hud::act $id]} { return $id } }
    regexp {^\.(?:tray\.all|bar\.numbers)\.([a-z]+)} $w -> id
    return $id
}

bind ChangeDrag <ButtonPress-1> { change::Press %W %X %Y; break }
bind ChangeDrag <B1-Motion> { change::Move %X %Y; break }
bind ChangeDrag <ButtonRelease-1> { change::Release %W %X %Y; break }
bind ChangeDrag <Key-space> { change::Tap %W; break }
bind ChangeDrag <Key-Return> { change::Tap %W; break }

proc change::Press {w x y} {
    variable held [list [Id $w] $x $y]
    variable moves 0
    variable slot -1
}

proc change::Move {x y} {
    variable held
    variable moves
    variable slot
    if {$held eq ""} return
    lassign $held id x0 y0
    if {!$moves} {
        # A finger is never quite still.
        if {hypot($x - $x0, $y - $y0) < 8} return
        set moves 1
        destroy .drag .gap
        frame .drag
        ztk::class .drag add card
        label .drag.name -text [hud::title $id]
        ztk::class .drag.name add row
        pack .drag.name -padx 16 -pady 12
        frame .gap
        ztk::class .gap add gap
        if {[In $id]} { app::class [Part $id] add away }
    }
    place .drag -x [expr {$x - [winfo rootx .]}] -y [expr {$y - [winfo rooty .] - 12}] -anchor s
    raise .drag
    if {[Moves $id]} { Beside $x $y; return }
    set slot [Slot $x $y]
    # An empty bar has no number to stand beside.
    if {$slot < 0 || $id in [Fixed] || [Now] eq ""} { place forget .gap; return }
    # The line shows where the number goes.
    set ids [Now]
    set last [expr {$slot >= [llength $ids]}]
    set f .bar.numbers.[lindex $ids [expr {$last ? "end" : $slot}]]
    place .gap -x [expr {[winfo rootx $f] - [winfo rootx .] + ($last ? [winfo width $f] : -9)}] -y [expr {[winfo rooty $f] - [winfo rooty .]}] -width 4 -height [winfo height $f]
    raise .gap
}

# The place in the bar at the point X Y of the screen, or -1 outside of it
proc change::Slot {x y} {
    set b .bar
    if {$y < [winfo rooty $b] - 10 || $y > [winfo rooty $b] + [winfo height $b] + 20 || $x < [winfo rootx $b] || $x > [winfo rootx $b] + [winfo width $b]} { return -1 }
    set n 0
    set best 0
    set least 1e9
    foreach id [Now] {
        set f .bar.numbers.$id
        set mid [expr {[winfo rootx $f] + [winfo width $f] / 2}]
        # The line of cells that is nearest counts first.
        set far [expr {abs($y - [winfo rooty $f] - [winfo height $f] / 2) * 4 + abs($x - $mid)}]
        if {$far < $least} { set least $far; set best [expr {$x > $mid ? $n + 1 : $n}] }
        incr n
    }
    return $best
}

# The same for a button, which can stand at each side too: `slot` is {l|c|r N}, where c is
# between the numbers. The line shows the place.
proc change::Beside {x y} {
    variable slot
    set b .bar
    set slot -1
    place forget .gap
    if {$y < [winfo rooty $b] - 10 || $x < [winfo rootx $b] || $x > [winfo rootx $b] + [winfo width $b]} return
    lassign [hud::sides] left right
    # All parts from the left to the right, each with the place before it
    set parts {}
    set n -1
    foreach id $left { lappend parts [hud::act $id] [list l [incr n]] }
    set fixed [lmap id [Fixed] { if {![winfo ismapped .bar.$id] || ($::hud::narrow && $id ne "fix")} continue; set _ .bar.$id }]
    foreach w $fixed { lappend parts $w [list l [llength $left]] }
    set n -1
    if {!$::hud::narrow} { foreach id [Now] { lappend parts [Part $id] [list c [incr n]] } }
    set n -1
    foreach id $right { lappend parts [hud::act $id] [list r [incr n]] }
    lappend parts .bar.turn [list r [llength $right]]
    # The first part whose middle is behind the finger. Behind the position and the ships there
    # is no place between these two: it is the one before them, or the one behind them.
    set over ""
    foreach {w at} $parts {
        set mid [expr {[winfo rootx $w] + [winfo width $w] / 2}]
        if {$w in $fixed} {
            set last [lindex $fixed end]
            set mid [expr {([winfo rootx [lindex $fixed 0]] + [winfo rootx $last] + [winfo width $last]) / 2}]
            if {$w ne [lindex $fixed 0]} continue
        }
        set over $w
        set slot $at
        if {$x < $mid} break
    }
    if {$slot eq "c 0" && $fixed eq "" && $left eq ""} { set slot {l 0} }
    place .gap -x [expr {[winfo rootx $over] - [winfo rootx .] - 2}] -y [expr {[winfo rooty $over] - [winfo rooty .] + 4}] -width 4 -height [expr {[winfo height $over] - 8}]
    raise .gap
}
proc change::Put {id side n} {
    if {$side eq "c"} {
        set from [lsearch -exact [Now] $id]
        if {$from >= 0 && $from < $n} { incr n -1 }
        if {$from != $n} { Add $id $n }
        return
    }
    set from [lsearch -exact [lindex [hud::sides] [expr {$side eq "r"}]] $id]
    if {$from >= 0 && $from < $n} { incr n -1 }
    if {$from != $n} { hud::put $id $side $n; Fill }
}

proc change::Drop {} {
    variable held {}
    variable moves 0
    destroy .drag .gap
    foreach id [All] { app::class [Part $id] remove away }
}

proc change::Release {w x y} {
    variable held
    variable moves
    variable slot
    if {$held eq ""} return
    set id [lindex $held 0]
    set moved $moves
    set to $slot
    Drop
    if {!$moved} { Tap $w; return }
    if {$to < 0} { if {[In $id]} { Take $id }; return }
    if {[Moves $id]} { Put $id {*}$to; return }
    set from [lsearch -exact [Now] $id]
    if {$from >= 0 && $from < $to} { incr to -1 }
    if {$from != $to} { Add $id $to }
}

proc change::Tap {w} {
    set id [Id $w]
    if {[string match .bar.* $w]} { Take $id } else { Add $id }
}
