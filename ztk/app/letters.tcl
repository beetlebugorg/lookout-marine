# The letters, and the size of text that a person chose in the system.
#
#   letters SIZE ?bold?     the font of the app with SIZE points of the screen, as
#                           the name of a font. It grows with the size of the
#                           system, as the sizes of theme.css do
#   letters::scale          1.0, or 1.15 for text that is 15 % larger
#   letters::look           reads the size of the system again, and lays out the
#                           window when it is another one
#
# A size in a -font value, such as {Inter -16}, never grows. So a measure with it is
# too small for the words of a widget. Measure and draw with `letters`.
#
# The bar at the foot of a small window has no room for much larger words, as the
# bars of a phone have none. `limited` has these parts with their size from theme.css
# and how many times larger they get at most.

namespace eval letters {
    variable now 1.0
    variable sheet ""
    variable limited {
        Label.big.little 28 1.4 Label.big.little.aged 24 1.4 Label.big.little.slim 24 1.15
        {Button.fix.little, Label.fix} 14 1.25 Label.name.little 13 1.25 {:root.slim Button.fix, :root.slim Label.fix, :root.slim Label.name.little} 13 1.0
        {:root.slim .bar.numbers Label.unit} 15 1.15
        Button.nav 13 1.15 {Button.nav.five, :root.slim Button.five} 12 1.15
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
    if {[winfo exists .chart]} { set ::screen::form ""; hud::Say; screen::layout }
}

# A person changes the size outside of the app. ztk has the new one a moment later.
bind . <<AppForeground>> {+after 300 letters::look}
