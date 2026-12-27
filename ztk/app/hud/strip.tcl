# The thin line at the foot of the bar, in a wide window: the scale at its left, and at
# its right one thing that the app says. With nothing to say that side is empty.
#
#   hud::strip W      makes the line. The screen puts the scale into it.
#   hud::Strip        writes the words again
#
# First come the words of the app that are about safety (hud::Dangerous), then the
# warning that the chart is larger than its survey, and then all other words of the app
# (hud::status). What is about safety has the color of a warning. A press on
# the words opens the page that they are about, and one on the scale asks for another. The
# line is low, so all of its height takes the press.

namespace eval hud {
    variable strip ""
    variable stripped ""
}

proc hud::strip {w} {
    variable strip $w
    variable stripped ""
    frame $w
    ztk::class $w add clear
    frame $w.rule -height 1
    ztk::class $w.rule add rule
    button $w.words -anchor e -command hud::Stripped
    ztk::class $w.words add thin
    pack $w.rule -fill x -padx 16
    # The bar keeps its height when a part comes or goes.
    frame $w.strut -width 1 -height 31
    ztk::class $w.strut add clear
    pack $w.strut -side right
    pack $w.words -side right -fill x -expand 1 -padx {16 8}
    Strip
}

proc hud::Stripped {} { {*}[lindex [Status] 1] }

proc hud::Strip {} {
    variable strip
    variable stripped
    variable over
    if {![winfo exists $strip]} return
    lassign [Status] text command
    # A word that can stand for days, such as "NOAA has new editions", never hides it.
    set danger [Dangerous]
    if {!$danger && $over ne ""} { set text $over; set command {}; set danger 1 }
    set now [list $text $command $danger]
    if {$now eq $stripped} return
    set stripped $now
    $strip.words configure -text $text -state [expr {$command eq "" ? "disabled" : "normal"}] -takefocus [expr {$command ne ""}]
    app::class $strip.words [expr {$danger ? "add" : "remove"}] warn
    ztk::accessible $strip.words -name $text
    if {$text eq ""} { pack forget $strip.words } else { pack $strip.words -side right -fill x -expand 1 -padx {16 8} }
}
