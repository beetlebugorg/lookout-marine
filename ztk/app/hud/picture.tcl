# The label of the picture under the chart, such as a satellite picture. A chart
# over a picture has no colors of the depths, so a person must see that one is
# there. It shows only where a picture covers the view.
#
#   hud::picture W COMMAND    the label. COMMAND runs when it comes, goes, or
#                             has another size.
#   hud::pictures             the pictures in this view: dicts of
#                             `lookout::raster list`, each with its `index`
#   hud::NextPicture          the next one, then none, then the first one
#   hud::Alone ?ON?           only the picture where one is, and no chart

namespace eval hud {
    variable picture ""
    variable pictured ""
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
    set p [Named]
    set text ""
    if {$p ne ""} {
        set state [expr {![dict get $p active] ? "off" : [::lookout::raster hidechart] ? "chart hidden" : ""}]
        set text [Short [Plain [dict get $p name]]][expr {$state ne "" ? " · $state" : ""}]
        ztk::accessible $picture -name "The picture under the chart: [Plain [dict get $p name]][expr {$state ne "" ? ", $state" : ""}]"
        ztk::class $picture [expr {$state eq "off" ? "add" : "remove"}] off
    }
    if {[$picture cget -text] ne $text} { $picture configure -text $text; {*}$pictured }
}

# The file of a KAP keeps its ending in the core.
proc hud::Plain {name} { regsub -nocase {\.(kap|mbtiles|pmtiles)$} $name {} }
proc hud::Short {name} { expr {[string length $name] > 26 ? "[string trimright [string range $name 0 24]]…" : $name} }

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
    ::lookout::raster hidechart $on
}
