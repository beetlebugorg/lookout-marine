# The thin line at the foot of the bar, in each window: the scale at its left, and at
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
    variable cut ""
}

proc hud::strip {w} {
    variable strip $w
    variable stripped ""
    variable cut ""
    frame $w
    ztk::class $w add plain
    frame $w.rule -height 1
    ztk::class $w.rule add rule
    button $w.words -anchor e -command hud::Stripped
    ztk::class $w.words add thin
    pack $w.rule -fill x -padx 16
    # The bar keeps its height when a part comes or goes.
    frame $w.strut -width 1 -height 31
    ztk::class $w.strut add clear
    pack $w.strut -side right
    pack $w.words -side right -fill x -expand 1 -padx {4 8}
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
    if {$now eq $stripped} { Narrow; return }
    set stripped $now
    $strip.words configure -state [expr {$command eq "" ? "disabled" : "normal"}] -takefocus [expr {$command ne ""}]
    app::class $strip.words [expr {$danger ? "add" : "remove"}] warn
    ztk::accessible $strip.words -name $text
    if {$text eq ""} { pack forget $strip.words } else { pack $strip.words -side right -fill x -expand 1 -padx {4 8} }
    Narrow
}

# What has no room beside the words goes: first the name of the scale, then its number,
# and then all of it. So a warning has the whole line of a small phone.
proc hud::Narrow {} {
    variable strip
    variable cut
    variable stripped
    variable scale
    lassign $stripped text
    # Words that are too long for the whole line lose their end. The page has all of
    # them. This runs for each picture of a drag, and it cuts only what is new.
    set most [expr {[winfo width .chart] - 12 - 32 - 14}]
    set now [list $text $most $::letters::now [ztk::class $strip.words]]
    if {$now ne $cut} {
        set cut $now
        $strip.words configure -text $text
        while {$most > 0 && [winfo reqwidth $strip.words] > $most && [string length $text] > 4} {
            set text [string range $text 0 end-1]
            $strip.words configure -text "[string trimright $text]…"
        }
    }
    set room [expr {[winfo width .chart] - 12 - 32 - ([winfo manager $strip.words] ne "" ? [winfo reqwidth $strip.words] + 14 : 0)}]
    set need [expr {[winfo reqwidth $scale.bar] + [winfo reqwidth $scale.distance] + 20}]
    if {[winfo manager $scale] eq "pack"} { if {$need > $room} { pack forget $scale } } elseif {$need <= $room && [$scale.number cget -text] ne ""} { screen::Inbar; return }
    foreach {part column} {number 2 band 3} {
        incr need [expr {[winfo reqwidth $scale.$part] + 6}]
        if {$need > $room} { grid forget $scale.$part } else { grid $scale.$part -row 0 -column $column -padx [expr {$part eq "number" ? {0 6} : 0}] -pady {6 10} }
    }
}
