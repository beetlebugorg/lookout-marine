# All commands in one menu.
#
#   menu::open W B  on Linux and Windows the button W on a large window, and on a
#                   Mac the menu bar of the system. A small window, a phone, and a
#                   tablet have the button B in the bar at the foot. It opens the
#                   page "More", which has only what is nowhere else on the screen.
#   menu::more SMALL     1 when the window has the button B and not W
#   menu::fill M    writes the menu as it is now
#   menu::new M     an empty menu. Its rows are high after the first touch of a
#                   finger.
#
# The texts, the keys, and what is off come from app/commands.tcl.

namespace eval menu {
    # The marks of the entries that are on or off
    variable on
    array set on {}
}

proc menu::open {w more {system ""}} {
    if {$system eq ""} { set system [tk windowingsystem] }
    destroy $more
    if {$system eq "aqua"} { Bar; return }
    button $more -image icon-more -text More -compound top -command {page::open More}
    ztk::class $more add nav
    if {$system in {uikit android}} return
    hud::round $w list Menu [list menu::Post $w] menu
    $w configure -text Menu -compound top
}

proc menu::more {small} { expr {[winfo exists .bar.buttons.more] && ($small || ![winfo exists .menu])} }

# The rows of "More". A row with no arrow does its work at once.
proc menu::More {} {
    page::to "Go to a place" "" "" goto::place 0 icon-none
    if {[commands::can fit]} { page::to [commands::text fit] "" "" {menu::Leave fit} 0 icon-none }
    page::to [commands::text vessels] "" "" {page::go Table "" ""}
    # The window of a phone is the whole screen.
    if {[tk windowingsystem] ni {uikit android}} { page::to [Full] "" "" {menu::Leave full} 0 icon-none }
}
page::define More menu::More
proc menu::Leave {id} { page::close; commands::run $id }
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
    tk_popup $w.m [winfo rootx $w] [expr {[winfo rooty $w] + [winfo height $w] + 6}]
}

proc menu::fill {m} {
    $m add cascade -label Chart -menu [new $m.chart]
    Chart $m.chart
    Items $m {boat vessels - charts folder file - full settings - licenses about}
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
    list -accelerator [commands::label $id] -command [list commands::run $id] -state [expr {[commands::can $id] ? "normal" : "disabled"}]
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
