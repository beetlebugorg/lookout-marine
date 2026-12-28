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
    # The box of the card when a page came out of it, and the size of the window then
    variable box {}
    # The sign that goes to the title of a page: IMAGE X Y
    variable flight ""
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
# A press on the menu button closes all that is open, and opens nothing in the same press.
proc menu::Post {w} { if {![All]} Card }

# Closes each part that a person opened. Gives 1 when there was one.
proc menu::All {} {
    set any 0
    foreach {is does} {shown close page::shown page::close here::shown goto::close {winfo exists .goto} goto::close change::on change::done} {
        if {[{*}$is]} { set any 1; {*}$does }
    }
    return $any
}

proc menu::shown {} { motion::here .menucard }

# With LAND, the card is a page that a person left, and only its cells come.
proc menu::Card {{land 0}} {
    hold::close
    if {[pick::shown]} pick::close
    if {[here::shown] || [winfo exists .goto]} { goto::close }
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
            grid .menucard.rule$row -row $row -column 0 -columnspan 3 -sticky new -padx 12
        }
        set column 0
        foreach {id icon text} $line {
            set b .menucard.$id
            button $b -image icon-$icon -text $text -compound top -command [list menu::Do $id [dict get $does $id]]
            ztk::class $b add nav
            if {$id in {fit scale} && ![commands::can $id]} { $b configure -state disabled }
            grid $b -row $row -column $column -sticky nsew -ipadx 2 -ipady 3
            incr column
        }
        incr row
    }
    grid columnconfigure .menucard all -weight 1 -uniform menu
    # The cells touch each other, so no press between two of them is lost.
    foreach b [winfo children .menucard] { if {[winfo class $b] eq "Frame"} { raise $b } }
    if {$land} { dict set ::motion::came .menucard from; motion::unveil .menucard }
    screen::layout
    if {!$::app::finger} { focus .menucard.goto }
}

# One card changes, and never a second one comes: the cells fade, the card grows to the
# size of the page, the icon goes to its place beside the title, and the rows come at
# their own place (Faye, 2026-12-28).
proc menu::Do {id command} {
    set b .menucard.$id
    ztk::class $b add lit
    if {$id in {goto scale}} { motion::end .goto; motion::from .goto $b; close; uplevel #0 $command; return }
    if {$id ni {ships charts boat settings}} { close; uplevel #0 $command; return }
    motion::end .page
    motion::from .page .menucard
    variable box [list [dict get $::motion::froms .page] [winfo width .] [winfo height .]]
    set x [expr {[winfo x .menucard] + [winfo x $b] + [winfo width $b] / 2}]
    set y [expr {[winfo y .menucard] + [winfo y $b] + [winfo height $b] / 2 - 10}]
    variable flight [list [$b cget -image] $x $y]
    motion::melt .menucard
    set ::page::coming 1
    uplevel #0 $command
    set ::page::coming 0
}

# The page has its place now: the sign flies to its title.
proc menu::Fly {} {
    variable flight
    if {$flight eq "" || [motion::less]} return
    lassign $flight image x y
    set flight ""
    if {[winfo exists .menucard]} { raise .menucard }
    destroy .menuicon
    label .menuicon -image $image
    ztk::class .menuicon add bare
    motion::fly .menuicon $x $y [list menu::Sign [image width $image] [winfo y .menucard]]
}
# The middle of the sign in the title of the page, when the page is at its end
proc menu::Sign {wide from} {
    if {![winfo exists .page.top.title] || ![page::shown]} return
    lassign [motion::Box .page [motion::at .page]] left top
    set e [expr {$from == $top ? 1.0 : min(1.0, max(0.0, double($from - [winfo y .page]) / ($from - $top)))}]
    list [expr {$left + [winfo x .page.top] + [winfo x .page.top.title] + $wide / 2 + 1}] \
        [expr {$top + [winfo y .page.top] + [winfo y .page.top.title] + [winfo height .page.top.title] / 2}] $e
}

# Back from the first page: the card gets its size again, and the cells come.
proc menu::back {} {
    variable box
    if {[lrange $box 1 2] ne [list [winfo width .] [winfo height .]]} { page::close; return }
    ztk::class .page add m-hide
    page::close [lindex $box 0] {menu::Card 1}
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
