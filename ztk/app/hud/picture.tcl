# The label of the picture under the chart, such as a satellite picture. A chart
# over a picture has no colors of the depths, so a person must see that one is
# there. It shows only where a picture covers the view.
#
#   hud::picture W COMMAND    the label. COMMAND runs when it comes, goes, or
#                             has another size.
#   hud::fitpicture ?ROOM?    cuts the name so that the label is not wider than
#                             ROOM. The state stays whole, and with no room
#                             for both it stands alone.
#   hud::pictures             the pictures in this view: dicts of
#                             `lookout::raster list`, each with its `index`
#   hud::NextPicture          the next one, then none, then the first one
#   hud::Alone ?ON?           only the picture where one is, and no chart

namespace eval hud {
    variable picture ""
    variable pictured ""
    # The name and the state that the label has, with no cut
    variable label {"" ""}
    # The marks of its menu
    variable chosen -1
    variable alone 0
}

proc hud::picture {w command} {
    variable picture $w
    variable pictured $command
    button $w -command hud::PictureMenu
    ztk::class $w add round picture
    app::on $w <<LookoutRaster>> hud::Picture
    Picture
}

proc hud::pictures {} {
    set i -1
    set out {}
    foreach p [::lookout::raster list] {
        incr i
        if {[dict get $p here]} { lappend out [dict replace $p index $i] }
    }
    return $out
}

# The picture that shows, else the first one
proc hud::Named {} {
    set all [pictures]
    foreach p $all { if {[dict get $p active]} { return $p } }
    lindex $all 0
}

proc hud::Picture {} {
    variable picture
    variable pictured
    variable label
    # The cell with the chart says it too (hud/choose.tcl).
    set p [expr {[choose::shows] ? "" : [Named]}]
    set now {"" ""}
    if {$p ne ""} {
        set state [expr {![dict get $p active] ? "off" : [::lookout::raster hidechart] ? "chart hidden" : ""}]
        set now [list [Plain [dict get $p name]] $state]
        ztk::accessible $picture -name "The picture under the chart: [Plain [dict get $p name]][expr {$state ne "" ? ", $state" : ""}]"
        ztk::class $picture [expr {$state eq "off" ? "add" : "remove"}] off
    }
    if {$label ne $now || ([$picture cget -text] eq "") != ($p eq "")} { set label $now; fitpicture; {*}$pictured }
}

proc hud::fitpicture {{room 10000}} {
    variable picture
    variable label
    lassign $label name state
    set tail [expr {$state ne "" ? " · $state" : ""}]
    for {set n 26} {$n >= 4} {incr n -1} {
        set text [Short $name $n]$tail
        if {[$picture cget -text] ne $text} { $picture configure -text $text }
        if {[winfo reqwidth $picture] <= $room} return
        set n [expr {min($n, [string length $name])}]
    }
    # On the smallest phone the state goes before the name.
    if {$state ne ""} { $picture configure -text [string totitle $state] }
}

# The file of a KAP keeps its ending in the core. Some makers of files write a
# line in the place of a blank.
proc hud::Plain {name} { string map {_ " "} [regsub -nocase {\.(kap|mbtiles|pmtiles)$} $name {}] }
proc hud::Short {name most} { expr {[string length $name] > $most ? "[string trimright [string range $name 0 $most-2]]…" : $name} }

proc hud::PictureMenu {} {
    variable picture
    variable chosen
    set m $picture.m
    destroy $m
    menu $m -tearoff 0
    set chosen -1
    foreach p [pictures] {
        if {[dict get $p active]} { set chosen [dict get $p index] }
        $m add radiobutton -label [Plain [dict get $p name]] -variable ::hud::chosen -value [dict get $p index] -command [list ::lookout::raster select [dict get $p index]]
    }
    $m add radiobutton -label "No picture" -variable ::hud::chosen -value -1 -command {::lookout::raster select -1}
    $m add separator
    menu::Alone $m
    $m add command -label "Add a file…" -command chart::choose
    tk_popup $m [winfo rootx $picture] [expr {[winfo rooty $picture] - [winfo reqheight $m] - 6}]
}

# With no picture at all, the key asks for one.
proc hud::NextPicture {} {
    if {[::lookout::raster list] eq ""} chart::choose elseif {[pictures] ne ""} { ::lookout::raster next }
}

proc hud::Alone {{on ""}} {
    if {$on eq ""} { set on [expr {![::lookout::raster hidechart]}] }
    # With each picture off there would be no chart at all, or a choice that nobody sees.
    if {$on && ![dict getdef [Named] active 0]} {
        if {[Named] eq ""} return
        ::lookout::raster select [dict get [Named] index]
    }
    ::lookout::raster hidechart $on
}
