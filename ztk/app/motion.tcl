# How the parts of the screen come and go. All times and curves are here.
#
#   motion::begin             reads what the system says about motion
#   motion::in W FORM         W has its place now, and comes in. FORM is "sheet"
#                             for one that rises from the foot of the window,
#                             "side" for one from the left edge, "lift" for a card
#                             in the middle, which goes at once, or "fade"
#   motion::out W ?SCRIPT?    W goes the same way back, and is destroyed then.
#                             SCRIPT runs after that
#   motion::here W            1 when W exists and is not on its way out. Ask this,
#                             and not `winfo exists`, for a part that goes
#   motion::end W             ends the way out of W at once
#   motion::pull HANDLES W COMMAND     a finger pulls the sheet W down by one of
#                             HANDLES. COMMAND closes it
#   motion::grow W WIDTH HEIGHT ?SCRIPT?    the edges of W go to that size. Nothing
#                             in W moves with them, so more or less of it shows.
#                             SCRIPT runs after each step
#   motion::size W ?WIDTH HEIGHT?    the size that W has now, or a new one at once
#   motion::near SCRIPT       SCRIPT moves the chart a short way, so its glide is
#                             short. A finger that stops it is no tap
#   motion::less              1 when the system asks for no motion
#   motion::shown PARTS       these parts fade in when they were not there
#
# A part on its way takes a press in its last place. One on its way out takes
# none: the press goes to the chart below it. Nothing waits for a motion, so a
# second press in the middle turns it around from where it is.
#
# An alarm, and a sign that says "do not trust this", never move and never fade.

namespace eval motion {
    # Milliseconds: a part comes, a part goes, a small part fades, and the chart
    # goes to another place
    variable in 260
    variable out 180
    variable fade 150
    variable chart 420
    variable near 300
    variable grow 150
    # W to {WIDTH HEIGHT} now, and to {FROM GOAL TIME SCRIPT} while it grows
    variable sizes {}
    variable grows {}
    variable ticks ""
    # A sheet starts as low as its height, in steps
    variable step 80
    variable steps 14
    # The way of a page from the left edge, and of a card
    variable side 700
    variable lift 28
    # A pull closes the sheet after this part of its height, or with this speed in
    # points for each second
    variable part 0.3
    variable speed 600
    # W to the script after its end, for each W on its way out
    variable going {}
    # The parts that came in, W to its form
    variable came {}
    variable there {}
    variable still 0
    # The press on a handle: its y, the place of the sheet, and the time and the y
    # of a moment before, for the speed
    variable grip {}
    variable pulled 0
    variable back ""
}

proc motion::begin {} {
    variable sizes {}
    variable grows {}
    variable came {}
    variable there {}
    variable going {}
    variable grip {}
    variable in
    variable out
    variable fade
    variable step
    variable steps
    variable side
    variable lift
    set css "
        .m-in { transition: translate ${in}ms cubic-bezier(0.2, 0.9, 0.3, 1), opacity ${fade}ms ease-out; }
        .m-out { transition: translate ${out}ms cubic-bezier(0.4, 0, 0.9, 0.6), opacity ${fade}ms ease-in; }
        .m-side { translate: -${side}px 0px; }
        .m-lift { translate: 0px ${lift}px; }
        .m-gone { opacity: 0; }
        .m-flat { box-shadow: none; }"
    for {set i 1} {$i <= $steps} {incr i} { append css "\n        .m-low$i { translate: 0px [expr {$i * $step}]px; }" }
    ztk::style add $css
    # The setting can change while the app runs, and has no event.
    bind . <FocusIn> {+motion::Setting}
    variable still ""
    Setting
}

proc motion::Now {} { clock milliseconds }

# 1 when the system asks for no motion
proc motion::less {} { ztk::animate reduce }

proc motion::Setting {} {
    variable still
    variable chart
    set new [less]
    if {$new eq $still} return
    set still $new
    set ::chart::glides [expr {!$still}]
    ::lookout::chart glide [expr {$still ? 0 : $chart / 1000.0}]
}

proc motion::size {w args} {
    variable sizes
    variable grows
    if {[llength $args]} { dict set sizes $w $args; dict unset grows $w }
    expr {[dict exists $sizes $w] ? [dict get $sizes $w] : ""}
}

proc motion::grow {w width height {script ""}} {
    variable sizes
    variable grows
    variable ticks
    set to [list $width $height]
    set now [size $w]
    if {$now eq "" || [less]} { size $w {*}$to; Sized $w $script; return }
    if {[dict exists $grows $w] ? [lindex [dict get $grows $w] 1] eq $to : $now eq $to} return
    dict set grows $w [list $now $to [Now] $script]
    after cancel $ticks
    Tick
}

proc motion::Sized {w script} {
    if {[winfo exists $w] && [winfo manager $w] eq "place"} { place $w -width [lindex [size $w] 0] -height [lindex [size $w] 1] }
    uplevel #0 $script
}

proc motion::Tick {} {
    variable sizes
    variable grows
    variable grow
    variable ticks
    foreach w [dict keys $grows] {
        if {![dict exists $grows $w]} continue
        lassign [dict get $grows $w] from to t script
        set left [expr {max(0, 1 - ([Now] - $t) / double($grow)) ** 3}]
        dict set sizes $w [lmap a $from b $to { expr {round($b + ($a - $b) * $left)} }]
        if {$left == 0} { dict unset grows $w }
        Sized $w $script
    }
    if {[dict size $grows]} { set ticks [after 12 motion::Tick] }
}

proc motion::near {script} {
    variable near
    variable chart
    if {[less]} { {*}$script; return }
    ::lookout::chart glide [expr {$near / 1000.0}]
    {*}$script
    ::lookout::chart glide [expr {$chart / 1000.0}]
    set ::chart::coast [expr {[chart::Now] + $near}]
}

proc motion::here {w} { variable going; expr {[winfo exists $w] && ![dict exists $going $w]} }

# The class of W outside of its place
proc motion::Away {w form} {
    variable step
    variable steps
    # ztk fades each part of a card by itself, so its shadow shows through and a
    # list stays. A card with content moves, and only a small part fades.
    switch $form { fade { return m-gone } side { return m-side } lift { return m-lift } }
    set high [expr {[winfo height $w] > 1 ? [winfo height $w] : [winfo reqheight $w]}]
    return m-low[expr {min($steps, max(1, int(ceil($high / double($step)))))}]
}

proc motion::in {w form} {
    variable came
    # A window that turned can have another form of it.
    set new [expr {![dict exists $came $w]}]
    dict set came $w $form
    if {!$new} return
    if {[less]} return
    # One frame has it outside, and from there it moves.
    update idletasks
    set away [Away $w $form]
    ztk::class $w add $away
    if {$form eq "fade"} { Flat $w }
    update idletasks
    ztk::class $w add m-in
    ztk::class $w remove $away
}

# The shadow comes when the part is there: through a thin one it looks dark.
proc motion::Flat {w} {
    variable fade
    ztk::class $w add m-flat
    after $fade [list motion::Full $w [winfo id $w]]
}

proc motion::Full {w id} { if {[here $w] && [winfo id $w] eq $id} { ztk::class $w remove m-flat } }

proc motion::out {w {script ""}} {
    variable came
    variable going
    variable out
    if {![here $w]} return
    dict set going $w $script
    if {[less] || ![dict exists $came $w] || [dict get $came $w] eq "lift" || ![winfo ismapped $w]} { end $w; return }
    if {[string match $w.* [focus]]} { focus . }
    Free $w
    ztk::class $w remove m-in
    ztk::class $w add m-out
    if {[dict get $came $w] eq "fade"} { ztk::class $w add m-flat }
    ztk::class $w add [Away $w [dict get $came $w]]
    after $out [list motion::Over $w [winfo id $w]]
}

# A press on W and its parts goes to the chart from now on.
proc motion::Free {w} {
    foreach c [winfo children $w] { Free $c }
    bindtags $w {LookoutChart all}
}

proc motion::Over {w id} { if {[winfo exists $w] && [winfo id $w] eq $id} { end $w } }

proc motion::end {w} {
    variable came
    variable going
    dict unset came $w
    if {![dict exists $going $w]} return
    set script [dict get $going $w]
    dict unset going $w
    destroy $w
    uplevel #0 $script
}

# ---- A finger pulls a sheet down

proc motion::pull {handles w command} {
    foreach h $handles {
        bind $h <Button-1> [list motion::Grip $w %Y]
        bind $h <B1-Motion> [list motion::Pull $w %Y]
        bind $h <ButtonRelease-1> [list motion::Let $w %Y $command]
    }
}

proc motion::Grip {w y} {
    variable grip {}
    variable came
    variable back
    if {![here $w] || ![dict exists $came $w] || [dict get $came $w] ne "sheet"} return
    after cancel $back
    set grip [list $y [dict get [place info $w] -y] [Now] $y]
}

proc motion::Pull {w y} {
    variable grip
    variable pulled [Now]
    if {$grip eq "" || ![here $w]} return
    lassign $grip y0 top t last
    # The speed is that of the last part of the way.
    set now [Now]
    if {$now - $t > 80} { set grip [list $y0 $top $now $y] }
    place $w -y [expr {$top + max(0, $y - $y0)}]
}

proc motion::Let {w y command} {
    variable grip
    variable part
    variable speed
    if {$grip eq "" || ![here $w]} return
    lassign $grip y0 top t last
    set grip {}
    set way [expr {$y - $y0}]
    set fast [expr {($y - $last) * 1000.0 / max(16, [Now] - $t)}]
    if {$way > $part * [winfo height $w] || ($way > 16 && $fast > $speed)} { {*}$command; return }
    if {$way > 0} { Back $w $top $way [Now] } else { screen::layout }
}

# The sheet goes up again after a pull that was too short.
proc motion::Back {w top way since} {
    variable back
    variable in
    if {![here $w]} return
    set left [expr {[less] ? 0 : max(0, 1 - ([Now] - $since) / double($in))}]
    if {$left == 0} { set back ""; place $w -y $top; screen::layout; return }
    place $w -y [expr {$top + round($way * $left ** 3)}]
    set back [after 12 [list motion::Back $w $top $way $since]]
}

# A finger moves the sheet now, or it is on its way back: the screen lets it be. A
# finger that the system took away gives no end, so this has one of its own.
proc motion::held {} {
    variable grip
    variable pulled
    variable back
    expr {($grip ne "" && [Now] - $pulled < 700) || ($back ne "" && $back in [after info])}
}

# ---- Small parts

proc motion::shown {parts} {
    variable there
    variable came
    set now [lmap w $parts { if {![here $w] || [winfo manager $w] eq ""} continue; set w }]
    # The first screen is there at once.
    if {$there ne ""} {
        foreach w $now {
            if {$w in $there} continue
            dict unset came $w
            in $w fade
        }
    }
    set there [list . {*}$now]
}
