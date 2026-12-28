# The menu of the app.
#
#   menu::open      on a Mac the menu bar of the system
#   menu::Post W    opens the card of the button W in the bar at the foot, or closes it
#   menu::Chart M   writes the menu for the chart as it is now
#   menu::new M     an empty menu. Its rows are high after the first touch of a
#                   finger.
#
# The card has three lines: where to look, how it looks, and the pages. The pages are the
# last, as the card stands above its button, so its foot is nearest to the finger. What a
# page has too is not on the card: Charts adds a file or a folder, and Settings has About.
#
# The texts, the keys, and what is off come from app/commands.tcl.

namespace eval menu {
    # The marks of the entries that are on or off
    variable on
    array set on {}
}

proc menu::open {{system ""}} {
    if {$system eq ""} { set system [tk windowingsystem] }
    if {$system eq "aqua"} Bar
}

proc menu::Full {} { expr {[window::isfull] ? "Leave full screen" : [commands::text full]} }

proc menu::new {m} {
    ::menu $m -tearoff 0
    if {$::app::finger} { ztk::class $m add finger }
    return $m
}

# A card of large buttons above the bar, the same on each device. A finger that brushes
# over it chooses nothing, and it never fills the window.
proc menu::Post {w} { if {[shown]} close else Card }

proc menu::shown {} { motion::here .menucard }

proc menu::Card {} {
    hold::close
    if {[pick::shown]} pick::close
    if {[here::shown] || [winfo exists .goto]} { goto::close }
    # A page that covers the chart is done when a person opens the menu again.
    if {[page::shown] && [screen::beside] eq ""} page::close
    motion::end .menucard
    motion::from .menucard .bar.turn
    set night [expr {[::lookout::mariner get scheme] ne "day"}]
    set lines [list \
        {goto place "Go to a place" ships ships "Ships around you" fit fit "Show all charts"} \
        [list night [expr {$night ? "day" : "night"}] [expr {$night ? "Day" : "Night"}] full full [string map {"Leave full screen" "Small window"} [Full]] change change "Change this bar"] \
        {charts charts Charts boat signal "Boat data" settings settings Settings}]
    # A phone has no other size of its window, and no other menu with the scale.
    if {[tk windowingsystem] in {uikit android}} { lset lines 1 [lreplace [lindex $lines 1] 3 5 scale scale Scale] }
    set does {goto {commands::run goto} ships {commands::run vessels} fit {commands::run fit} night screen::toggle full {commands::run full} scale {commands::run scale} change change::show charts {commands::run charts} boat {commands::run boat} settings {commands::run settings}}
    frame .menucard
    ztk::class .menucard add card
    set row 0
    foreach line $lines {
        if {$row} {
            frame .menucard.rule$row -height 1
            ztk::class .menucard.rule$row add rule
            grid .menucard.rule$row -row $row -column 0 -columnspan 3 -sticky ew -padx 12
            incr row
        }
        set column 0
        foreach {id icon text} $line {
            set b .menucard.$id
            button $b -image icon-$icon -text $text -compound top -command [list menu::Do $id [dict get $does $id]]
            ztk::class $b add nav
            if {$id in {fit scale} && ![commands::can $id]} { $b configure -state disabled }
            grid $b -row $row -column $column -sticky nsew -padx 2 -pady 3
            incr column
        }
        incr row
    }
    grid columnconfigure .menucard all -weight 1 -uniform menu
    screen::layout
    if {!$::app::finger} { focus .menucard.goto }
}

# What a button opens grows out of that button. A page ends at the same corner as the
# card and is larger, so the card stays below it until the page covers it.
proc menu::Do {id command} {
    set b .menucard.$id
    switch $id {
        ships - charts - boat - settings {
            motion::end .page
            motion::from .page $b
            motion::stay .menucard
        }
        goto - scale { motion::end .goto; motion::from .goto $b; close }
        default close
    }
    uplevel #0 $command
}

proc menu::close {} {
    if {![shown]} return
    if {[string match .menucard* [focus]]} { focus .chart }
    motion::out .menucard
}

# With its right edge at that of the bar, and its foot above the bar. The lowest windows
# have no room for that, and it lies on the bar there.
proc menu::stand {left top right bottom} {
    if {![shown]} return
    set width [expr {min($right - $left, [letters::huge] ? 560 : 390)}]
    foreach b [winfo children .menucard] { if {[winfo class $b] eq "Button"} { $b configure -wraplength [expr {$width / 3 - 16}] } }
    update idletasks
    set bottom [expr {max($bottom, $top + [winfo reqheight .menucard])}]
    place .menucard -x $right -y $bottom -anchor se -width $width -height [winfo reqheight .menucard]
    raise .menucard
    if {[winfo exists .alert]} { raise .alert }
    motion::in .menucard card
}

proc menu::Chart {m} {
    variable on
    Items $m {zoom-in zoom-out fit north - goto scale -}
    $m add cascade -label Colors -menu [new $m.colors]
    set on(scheme) [::lookout::mariner get scheme]
    foreach s {day dusk night} {
        $m.colors add radiobutton -label [string totitle $s] -variable ::menu::on(scheme) -value $s -command [list screen::scheme $s]
    }
    $m.colors add separator
    Items $m.colors scheme
    foreach id {text soundings other} {
        set on($id) [commands::shows $id]
        $m add checkbutton -label [commands::text $id] -variable ::menu::on($id) {*}[Rest $id]
    }
    $m add separator
    if {[hud::pictures] ne ""} {
        Items $m picture
        Alone $m
    }
    Items $m pictures
    if {[commands::can forget]} { Items $m forget }
}

# Where a picture is, it covers the chart.
proc menu::Alone {m} {
    variable on
    set on(alone) [::lookout::raster hidechart]
    $m add checkbutton -label [commands::text alone] -variable ::menu::on(alone) {*}[Rest alone]
}

proc menu::Items {m ids} {
    foreach id $ids {
        if {$id eq "-"} { $m add separator; continue }
        set text [expr {$id eq "full" ? [Full] : [commands::text $id]}]
        $m add command -label $text {*}[Rest $id]
    }
}

proc menu::Rest {id} {
    # A finger has no keys.
    list -accelerator [expr {$::app::finger ? "" : [commands::label $id]}] -command [list commands::run $id] -state [expr {[commands::can $id] ? "normal" : "disabled"}]
}

# The bar of a Mac. Its first menu has About, and the system adds the settings
# and the end of the app. Each menu is new when a person opens it.
proc menu::Bar {} {
    destroy .menubar
    ::menu .menubar -tearoff 0
    .menubar add cascade -menu [::menu .menubar.apple -tearoff 0]
    Items .menubar.apple about
    foreach {name label ids} {file File {charts folder file - boat} chart Chart {}} {
        set m [::menu .menubar.$name -tearoff 0]
        $m configure -postcommand [list menu::Again $m $ids]
        .menubar add cascade -label $label -menu $m
        Again $m $ids
    }
    . configure -menu .menubar
}
proc menu::Again {m ids} {
    $m delete 0 end
    destroy {*}[winfo children $m]
    if {$ids eq ""} { Chart $m } else { Items $m $ids }
}
