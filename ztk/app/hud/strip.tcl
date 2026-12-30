# What the app says, in a line at the top of the bar, and in a narrow window also the
# line at the foot of it: the button of the boat, the position, and the menu.
#
#   hud::strip W      makes both
#   hud::Strip        writes the words again
#
# First come the words of the app that are about safety (hud::Dangerous), then the
# warning that the chart is larger than its survey, and then all other words of the app
# (hud::status). What is about safety has the color of a warning. A press on
# the words opens the page that they are about.

namespace eval hud {
    variable strip ""
    variable stripped ""
    variable cut ""
    variable fitted ""
}

proc hud::strip {w} {
    variable fitted ""
    variable narrow 0
    variable stacked 0
    variable strip $w
    variable stripped ""
    variable cut ""
    frame $w
    ztk::class $w add plain
    # The line above the numbers of a narrow window, with the parts of `upper`
    frame .bar.line
    ztk::class .bar.line add clear
    frame .bar.line.mid -width 1
    ztk::class .bar.line.mid add rule
    frame .bar.lineend -height 1
    ztk::class .bar.lineend add rule
    frame $w.rule -height 1
    ztk::class $w.rule add rule
    # The words are also at the top of the bar, so they are no child of this line. There
    # the loss of the position has its own line, so no warning hides another.
    button .bar.lost -anchor w -command {page::open "Boat data"}
    foreach class {thin warn} { ztk::class .bar.lost add $class }
    button .bar.words -anchor w -command hud::Stripped
    foreach r {.bar.between .bar.under} { frame $r -height 1; ztk::class $r add rule }
    ztk::class .bar.words add thin
    pack $w.rule -fill x -padx 16
    # Between the parts of a narrow window
    foreach side {left mid right} { frame $w.$side -width 1; ztk::class $w.$side add rule }
    Strip
}

proc hud::Stripped {} { variable stripped; {*}[lindex $stripped 1] }

proc hud::Strip {} {
    variable strip
    variable stripped
    variable over
    if {![winfo exists $strip]} return
    lassign [Status] text command
    # A word that can stand for days, such as "NOAA has new editions", never hides it.
    set danger [Dangerous]
    if {!$danger && $over ne ""} { set text $over; set command {}; set danger 1 }
    variable narrow
    set gone [expr {$narrow ? [lost] : ""}]
    if {$gone ne ""} { .bar.lost configure -text $gone; ztk::accessible .bar.lost -name $gone }
    set now [list $text $command $danger [expr {$gone ne ""}]]
    if {$now eq $stripped} { Narrow; return }
    set stripped $now
    .bar.words configure -state [expr {$command eq "" ? "disabled" : "normal"}] -takefocus [expr {$command ne ""}]
    app::class .bar.words [expr {$danger ? "add" : "remove"}] warn
    ztk::accessible .bar.words -name $text
    Words
    Narrow
    # The bar gets higher for the words.
    after idle {if {[winfo exists .bar]} screen::layout}
}

# The words have a line of their own at the top of the bar, and in a narrow window the
# loss of the position has one above it: none hides the other.
proc hud::Words {} {
    variable stripped
    variable narrow
    if {![winfo exists .bar.numbers] || [winfo manager .bar.numbers] ne "pack"} return
    foreach w {.bar.lost .bar.between .bar.words .bar.under .bar.line .bar.lineend} { pack forget $w }
    foreach w {.bar.lost .bar.words} there [list [lindex $stripped 3] [expr {[lindex $stripped 0] ne ""}]] {
        if {$there} { pack $w -before .bar.numbers -side top -fill x -padx 2 }
    }
    # With no number between them, the line at the foot has a rule of its own.
    if {[Said] ne "" && !($narrow && [bare] && ![Lined])} { pack .bar.under -before .bar.numbers -side top -fill x }
    if {[llength [Said]] == 2} { pack .bar.between -after .bar.lost -side top -fill x }
    if {[Lined]} {
        pack .bar.line -before .bar.numbers -side top -fill x
        if {![bare]} { pack .bar.lineend -before .bar.numbers -side top -fill x }
    }
}
# 1 when there is a line above the numbers
proc hud::Lined {} { variable narrow; expr {$narrow && [uppers] ne ""} }
# The lines at the top
proc hud::Said {} { lmap w {.bar.lost .bar.words} { if {[winfo manager $w] eq ""} continue; set w } }
# The widths of the settings, of the place, of the button of the boat, and of the compass
proc hud::Ends {} { expr {[winfo reqwidth .bar.turn] + [winfo reqwidth .bar.goto] + [winfo reqwidth .follow] + [winfo reqwidth .compass]} }
proc hud::Foot {} {
    variable narrow
    expr {$narrow ? 45 : 0}
}
# The height of the lines at the top, with a rule below each
proc hud::Over {} {
    tcl::mathop::+ [expr {[winfo manager .bar.line] ne "" ? [winfo reqheight .bar.line] + ![bare] : 0}] {*}[lmap w [Said] { expr {[winfo reqheight $w] + 1} }]
}

# A long position with the word "Cross", and with larger text, is whole on a small phone too.
proc hud::Whole {room least} {
    variable fix
    variable fitted
    set now [list $room [$fix.text cget -text] [$fix.who cget -text] $::letters::now [expr {"slim" in [ztk::class .]}]]
    if {$now ne $fitted} {
        set fitted $now
        $fix.text configure -font TkDefaultFont
        app::class $fix.text remove tight
        if {[Wider $room]} { app::class $fix.text add tight }
        for {set size 14} {[Wider $room] && $size > $least} {incr size -1} { $fix.text configure -font [list Inter -$size bold] }
    }
    expr {![Wider $room]}
}
# 1 when the position does not fit into ROOM and the line at the foot
proc hud::Wider {room} { variable fix; expr {[winfo reqwidth $fix] > $room || [winfo reqheight $fix.text] > [Foot] - 3} }

# What has no room beside the words goes: first the name of the scale, then its number,
# and then all of it. So a warning has the whole line of a small phone.
proc hud::Narrow {} {
    variable strip
    variable cut
    variable stripped
    variable narrow
    variable fix
    lassign $stripped text
    # Words that are too long for the whole line lose their end. The page has all of
    # them. This runs for each picture of a drag, and it cuts only what is new.
    set most [expr {[winfo width .chart] - 20}]
    set now [list $text $most $::letters::now [ztk::class .bar.words]]
    if {$now ne $cut} {
        set cut $now
        .bar.words configure -text $text
        while {$most > 0 && [winfo reqwidth .bar.words] > $most && [string length $text] > 4} {
            set text [string range $text 0 end-1]
            .bar.words configure -text "[string trimright $text]…"
        }
    }
    # The edges, the two buttons, and the gaps between all of them
    if {$narrow && [winfo manager $fix] ne ""} { Whole [expr {[winfo width .chart] - 12 - [Ends] - 18}] 9 }
}
