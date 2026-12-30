# The letters, and the size of text that a person chose in the system.
#
#   letters SIZE ?bold?     the font of the app with SIZE points of the screen, as
#                           the name of a font. It grows with the size of the
#                           system, as the sizes of theme.css do
#   letters::scale          1.0, or 1.15 for text that is 15 % larger
#   letters::huge           1 for the sizes that a system has for people who see
#                           little. Parts that stand side by side go below each other
#   letters::whole W ROOM SIZE ?WEIGHT? ?BETWEEN?   no word of W breaks in the middle:
#                           with one that is wider than ROOM, the letters get smaller
#                           until it fits. SIZE is that of theme.css, and BETWEEN has
#                           the letters between two words: a new line for whole lines
#   letters::menu M WIDTH HEIGHT          the same for each line of a menu
#   letters::look           reads the size of the system again, and lays out the
#                           window when it is another one
#
# A size in a -font value, such as {Inter -16}, never grows. So a measure with it is
# too small for the words of a widget. Measure and draw with `letters`.
#
# The bar at the foot of a small window has no room for much larger words, as the
# bars of a phone have none. A title is large already, and a switch has no words, so
# they grow less too. An alarm is of no use when its end is below the window. `limited`
# has these parts with their size from theme.css and how many times larger they get at
# most.

namespace eval letters {
    variable now 1.0
    variable sheet ""
    variable limited {
        Label.big 34 1.25 Label.big.large 31 1.2 {Label.big.slim, Label.big.low} 28 1.15 Label.big.large.slim 25 1.1 Label.place 20 1.25 Label.place.foot 14 1.3
        Label.place.foot.slim 13 1.15 Label.place.foot.tight 12 1.15 Label.place.low 17 1.15 {Frame.numbers Label.name, Frame.fix Label.name, Frame.fix Label.far} 13 1.5 {Frame.numbers Label.unit} 15 1.5
        {:root.slim Frame.numbers Label.name} 12 1.3 {:root.slim Frame.numbers Label.age} 11 1.3 {:root.slim Frame.numbers Label.unit} 13 1.4
        {Label.thin, Button.thin} 12 1.3 Label.big.tall 41 1.15 Label.title 20 2.0 Checkbutton.switch 25 1.5 Button.word 17 1.8 Label.here 27 1.5 Label.alerttitle 18 2.0 Label.alertbody 15 2.2 Label.alertnote 15 2.2
        Button.chip 15 1.8 Button.two 15 2.0 Button.nav 13 2.4 Button.nav.less 13 1.7 Button.north 14 1.5
        {:root.slim Label.alerttitle} 18 1.6 {:root.slim Label.alertbody, :root.slim Label.alertnote} 15 1.7 {Frame.note Label} 15 2.0 Label.lined 16 2.0
        {Frame.tray Label.word} 14 2.0 {Frame.start Button} 17 1.6 {Frame.start Label.sub} 14 1.6 {Frame.start Label.early} 17 1.6
    }
}

proc letters {size {weight normal}} {
    set name letters$size$weight
    if {$name ni [font names]} { font create $name -family Inter -size -$size -weight $weight }
    return $name
}

proc letters::scale {} {
    expr {double([font measure [letters 100] Hamburg]) / [font measure {Inter -100} Hamburg]}
}

proc letters::huge {} { variable now; expr {$now > 1.5} }
proc letters::larger {} { variable now; expr {$now > 1.1} }

proc letters::whole {w room size {weight bold} {between " \n\t"}} {
    variable now
    variable limited
    # With this name the size comes from theme.css again.
    set font TkDefaultFont
    if {[huge]} {
        foreach class [ztk::class $w] {
            foreach {who - most} $limited { if {$who eq "[winfo class $w].$class"} { set size [expr {$size * min(1.0, $most / $now)}] } }
        }
        set real [expr {$size * $now}]
        set wide 0
        foreach word [split [$w cget -text] $between] { set wide [expr {max($wide, [font measure [list Inter -100 $weight] $word])}] }
        # A point more, as the letters stand on whole points
        if {$wide * $real / 100 > $room - 2} { set font [list Inter [expr {-int(100.0 * ($room - 2) / $wide)}] $weight] }
    }
    if {[$w cget -font] ne $font} { $w configure -font $font }
}

proc letters::menu {m width height} {
    if {![huge]} return
    update idletasks
    for {set size 48} {$size > 16 && ([winfo reqwidth $m] > $width || [winfo reqheight $m] > $height)} {incr size -2} {
        $m configure -font [list Inter -$size]
        update idletasks
    }
}

proc letters::look {} {
    variable now
    variable sheet
    variable limited
    set scale [scale]
    if {abs($scale - $now) < 0.01} return
    set now $scale
    if {$sheet ne ""} { ztk::style remove $sheet; set sheet "" }
    set rules [lmap {who size most} $limited {
        if {$scale <= $most} continue
        string cat $who " { font-size: " [format %.2f [expr {$size * $most / $scale}]] "px; }"
    }]
    if {$rules ne ""} { set sheet [ztk::style add [join $rules \n]] }
    # Each part of the window has words, so all of it gets its place again.
    if {[winfo exists .chart]} { set ::screen::form ""; hud::Say; page::refresh; screen::layout }
}

# A person changes the size outside of the app. ztk has the new one a moment later.
bind . <<AppForeground>> {+after 300 letters::look}
