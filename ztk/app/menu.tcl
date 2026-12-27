# All commands in one menu.
#
#   menu::open      on a Mac the menu bar of the system. The button in the bar at the
#                   foot is there on each system
#   menu::Post W    opens the menu of the button W
#   menu::fill M    writes the menu as it is now
#   menu::new M     an empty menu. Its rows are high after the first touch of a
#                   finger.
#
# The four that a person needs most stand first: Charts, Boat data, the colors, and
# Settings. What the menu bar of a Mac has already is not in the menu of the button.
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

proc menu::Post {w} {
    destroy $w.m
    new $w.m
    fill $w.m
    # A low window has no room for the high rows of a finger.
    foreach {how class} {add low remove finger} {
        update idletasks
        if {[winfo reqheight $w.m] > [winfo height .]} { ztk::class $w.m $how $class }
    }
    # Very large words need the room of the keys.
    if {[letters::huge]} { for {set i 0} {$i <= [$w.m index end]} {incr i} { if {[$w.m type $i] eq "command"} { $w.m entryconfigure $i -accelerator "" } } }
    letters::menu $w.m [expr {[winfo width .] - 12}] [expr {[winfo height .] - 12}]
    # Above the button, with its right edge at that of the bar
    tk_popup $w.m [expr {[winfo rootx .bar] + [winfo width .bar] - [winfo reqwidth $w.m]}] [expr {max([winfo rooty .], [winfo rooty .bar] - [winfo reqheight $w.m] - 6)}]
}

proc menu::fill {m} {
    set night [expr {[::lookout::mariner get scheme] ne "day"}]
    Items $m {charts boat}
    $m add command -label [expr {$night ? "Day" : "Night"}] -command screen::toggle
    Items $m {settings}
    $m add separator
    set phone [expr {[tk windowingsystem] in {uikit android}}]
    # With no other menu for the chart, the scale has its line here.
    set more [expr {!$phone && [tk windowingsystem] ne "aqua" && [winfo height .] >= 480}]
    Items $m [list vessels goto {*}[expr {$more || [tk windowingsystem] eq "aqua" ? "" : "scale"}] fit]
    if {!$phone} { Items $m full }
    # A low window has no room for all of them. The pages of the charts and of the
    # settings have them too.
    if {$more} {
        $m add cascade -label "More for the chart" -menu [new $m.chart]
        Chart $m.chart
        Items $m {folder file about}
    }
    $m add separator
    $m add command -label "Change this bar" -command change::show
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
