# All commands in one menu.
#
#   menu::open W    on Linux and Windows the button W on the chart, and on a Mac
#                   the menu bar of the system. A phone and a tablet have none.
#   menu::fill M    writes the menu as it is now
#   menu::new M     an empty menu. Its rows are high after the first touch of a
#                   finger.
#
# The texts, the keys, and what is off come from app/commands.tcl.

namespace eval menu {
    # The marks of the entries that are on or off
    variable on
    array set on {}
    # `tk touchscreen` does not know the screens of Linux.
    variable finger 0
    bind all <<TouchBegan>> {+set ::menu::finger 1}
}

proc menu::open {w {system ""}} {
    if {$system eq ""} { set system [tk windowingsystem] }
    if {$system eq "aqua"} { Bar; return }
    if {$system in {uikit android}} return
    hud::round $w list Menu [list menu::Post $w] menu
    $w configure -text Menu -compound top
}

proc menu::new {m} {
    variable finger
    ::menu $m -tearoff 0
    if {$finger} { ztk::class $m add finger }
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
    Items $m {boat - charts folder file - full settings - licenses about}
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
}

proc menu::Items {m ids} {
    foreach id $ids {
        if {$id eq "-"} { $m add separator; continue }
        set text [expr {$id eq "full" && [window::isfull] ? "Leave full screen" : [commands::text $id]}]
        $m add command -label $text {*}[Rest $id]
    }
}

# A narrow window has no room for the keys, and a touch screen has mostly none.
proc menu::Rest {id} {
    variable finger
    set key [expr {$finger && !$::screen::wide ? "" : [commands::label $id]}]
    list -accelerator $key -command [list commands::run $id] -state [expr {[commands::can $id] ? "normal" : "disabled"}]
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
