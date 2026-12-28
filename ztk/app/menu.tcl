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
    # The sign that goes to the title of a page, {IMAGE X Y}, and where it came from
    variable flight ""
    variable cell ""
    # 1 while the card comes again when the page is gone
    variable comes 0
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
    variable comes 0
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
    if {$land} { dict set ::motion::came .menucard from; motion::Cover .menucard }
    screen::layout
    if {$land} { motion::Uncover .menucard }
    if {!$::app::finger} { focus .menucard.goto }
}

# One card changes, and never a second one comes: the cells fade, the card grows to the
# size of the page, the icon goes to its place beside the title, and the rows come at
# their own place.
proc menu::Do {id command} {
    set b .menucard.$id
    ztk::class $b add lit
    if {$id in {goto scale}} { motion::end .goto; motion::from .goto $b; close; uplevel #0 $command; return }
    if {$id ni {ships charts boat settings}} { close; uplevel #0 $command; return }
    motion::end .page
    motion::from .page .menucard
    variable box [list [dict get $::motion::froms .page] [winfo width .] [winfo height .]]
    set image [$b cget -image]
    lassign [Middle $b $image] x y
    variable flight [list $image $x $y]
    variable cell $flight
    # The sign itself goes, so none stays behind.
    if {![motion::less]} { $b configure -image [Empty $image] }
    motion::melt .menucard
    set ::page::coming 1
    try { uplevel #0 $command } finally { set ::page::coming 0 }
}

# The middle of the sign in the cell B: above its word, and both in the middle of B
proc menu::Middle {b image} {
    list [expr {[winfo x .menucard] + [winfo x $b] + [winfo width $b] / 2}] \
        [expr {[winfo y .menucard] + [winfo y $b] + ([winfo height $b] - [winfo reqheight $b]) / 2 + [Above $b $image]}]
}
# From the top of what B asks for to the middle of its sign
proc menu::Above {b image} {
    set word [font metrics [$b cget -font] -linespace]
    expr {([winfo reqheight $b] - $word) / 2}
}
proc menu::Empty {image} {
    set name menu-empty-[image width $image]x[image height $image]
    if {$name ni [image names]} { image create photo $name -width [image width $image] -height [image height $image] }
    return $name
}

# The page has its place now: the sign goes with it to its title, and is the sign there.
proc menu::Fly {} {
    variable flight
    if {$flight eq "" || [motion::less]} { set flight ""; return }
    lassign $flight image x y
    set flight ""
    if {[winfo exists .menucard]} { raise .menucard }
    .page.top.sign configure -image [Empty $image]
    Sign $image
    motion::fly .menuicon $x $y menu::There [list menu::Landed $image]
}
proc menu::Sign {image} {
    destroy .menuicon
    label .menuicon -image $image
    ztk::class .menuicon add bare
}
proc menu::Landed {image} {
    if {[winfo exists .page.top.sign]} { .page.top.sign configure -image $image }
    destroy .menuicon
}
# The middle of the sign in the title of the page, as the page stands now. The sign is
# there before the rows show, so it does not go through them, and rides on the page then.
proc menu::There {} {
    if {![page::shown] || ![winfo exists .page.top.sign]} return
    set w .page.top.sign
    set part [motion::part .page]
    list [expr {[winfo rootx $w] - [winfo rootx .] + [winfo width $w] / 2}] [expr {[winfo rooty $w] - [winfo rooty .] + [winfo height $w] / 2}] \
        [expr {min(1.0, $part / 0.6)}] [expr {$part < 1}]
}

# Back from the first page: the card gets its size again, the sign goes back to its
# cell, and the others come.
proc menu::back {} {
    variable box
    variable cell
    if {[lrange $box 1 2] ne [list [winfo width .] [winfo height .]]} { page::close; return }
    lassign $cell image x y
    lassign [There] x0 y0
    # A press that comes early: the sign turns where it is, also when it did not leave yet.
    variable flight
    if {$flight ne ""} { lassign $flight - x0 y0 } elseif {[winfo exists .menuicon]} {
        set at [place info .menuicon]
        set x0 [dict get $at -x]
        set y0 [dict get $at -y]
    }
    set flight ""
    set flies [expr {$y0 ne "" && ![motion::less]}]
    if {$flies} { .page.top.sign configure -image [Empty $image]; Sign $image }
    set start [expr {max(0.01, [motion::part .page])}]
    variable comes 1
    page::close [lindex $box 0] menu::Return
    if {$flies} { motion::fly .menuicon $x0 $y0 [list menu::Home $x $y $start] [list after $::motion::veil [list menu::Away [winfo id .menuicon]]] }
}
proc menu::Return {} { variable comes; if {$comes} { Card 1 } }
# Takes the sign ID away, and not one that a later press made.
proc menu::Away {id} { if {[winfo exists .menuicon] && [winfo id .menuicon] eq $id} { destroy .menuicon } }
# START is the part of its way that the page had when the person went back.
proc menu::Home {x y start} {
    if {![winfo exists .page]} { return [list $x $y 1.0] }
    list $x $y [expr {min(1.0, max(0.0, 1 - [motion::part .page] / $start))}] 1
}

proc menu::close {} {
    # A card that is still to come, after a page that goes back, comes no more: what a
    # person did last wins.
    variable comes
    if {$comes} { set comes 0; destroy .menuicon }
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
