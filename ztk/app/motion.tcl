# How the parts of the screen come and go. All times and curves are here.
#
#   motion::begin             reads what the system says about motion
#   motion::in W FORM         W has its place now, and comes in. FORM is "sheet"
#                             for one that rises from the foot of the window,
#                             "side" for one from the left edge, "lift" for a card
#                             in the middle, "card" for a small card with words,
#                             or "fade" for one thing. The first three need -y,
#                             -height, and the anchor nw or sw in the place.
#                             "line FROM" grows out of the part FROM, whose place
#                             has the same corner, and goes back into it
#   motion::out W ?SCRIPT?    W goes the same way back, and is destroyed then.
#                             SCRIPT runs after that
#   motion::from W PART       W grows out of the part PART, or goes back into it. Call
#                             it before `in` or `out`. What a press opens comes out
#                             of what was pressed
#   motion::here W            1 when W exists and is not on its way out. Ask this,
#                             and not `winfo exists`, for a part that goes
#   motion::end W             ends the way out of W at once
#   motion::pull HANDLES W COMMAND ?STRETCH?     a finger pulls the sheet W down by
#                             one of HANDLES. COMMAND closes it. One with the form
#                             "line" goes up to close and down for more: "STRETCH
#                             most" gives its largest height, "STRETCH tall" 1
#                             when it is large, and "STRETCH 1" or
#                             "STRETCH 0" makes it large or small and gives the
#                             height for that. A press on the first of HANDLES
#                             closes it too
#   motion::go LON LAT ?OPTION VALUE ...?      the chart glides there, as with
#                             lookout::chart go
#   motion::slide DX DY       the chart glides by so many points. It waits for the
#                             end of a glide to another place
#   motion::grow W WIDTH HEIGHT ?SCRIPT?    the edges of W go to that size. Nothing
#                             in W moves with them, so more or less of it shows.
#                             SCRIPT runs after each step
#   motion::size W ?WIDTH HEIGHT?    the size that W has now, or a new one at once
#   motion::busy              1 while an edge is on its way. A new place for a part
#                             ends its way with a jump, so wait for the end
#   motion::near SCRIPT       SCRIPT moves the chart a short way, so its glide is
#                             short. A finger that stops it is no tap
#   motion::less              1 when the system asks for no motion
#   motion::shown PARTS       these parts fade in when they were not there
#
# A part on its way takes a press in its last place. One on its way out takes
# none: the press goes to the chart below it. Nothing waits for a motion, so a
# second press in the middle turns it around from where it is.
#
# A slow computer can need 100 ms and more for a picture, most of all for the first
# one of a new card. So the time of a card counts from its last picture, and one
# picture uses no more than a sixth of the time: the way takes longer there, and has
# six pictures or more. The app measures the pictures of each card. After a card
# with slow ones, the next cards do not travel: they fade in at their place, over
# the last points of the way. A fast card later brings the travel back.
#
# An alarm, and a sign that says "do not trust this", never move and never fade.

namespace eval motion {
    # How a page and a report come: "grow" is one card that gets higher, out of
    # the bar, "soft" fades in over a short way, and "slide" goes the whole way
    # from the edge
    variable way grow
    # Milliseconds and the first height of a card that grows
    variable rise 340
    variable shrink 240
    variable small 44
    # Milliseconds for one picture, from which on a computer is slow. "slow" is 1
    # after a card with such pictures. The cards that came in while it was 1 are
    # in "plain".
    variable heavy 40
    variable slow 0
    variable plain {}
    # When the glide of the chart is over
    variable until 0
    # Each card on its way: {place PLACE row ROW from PART to PART since TIME seen
    # TIME}, with the time of the last picture in "seen"
    variable cards {}
    # Milliseconds: a part comes and goes softly, it slides in and out, a small
    # part fades, and the chart goes to another place
    variable soft 220
    # A page inside of a card comes from the side: milliseconds, and how far
    variable turn 260
    variable far 480
    variable softout 150
    variable in 380
    variable out 240
    variable fade 150
    variable chart 420
    variable near 300
    variable grow 150
    # W to {WIDTH HEIGHT} now, and to {FROM GOAL TIME SCRIPT SEEN} while it grows
    variable sizes {}
    variable grows {}
    variable ticks ""
    # A sheet starts as low as its height, in steps
    variable step 80
    variable steps 14
    # The way of a page from the left edge, and of a card
    variable side 700
    variable lift 24
    # A pull closes the sheet after this part of its height, or with this speed in
    # points for each second
    variable part 0.3
    variable speed 600
    # W to the script after its end, for each W on its way out
    variable going {}
    # The parts that came in, W to its form
    variable came {}
    # W to the size {WIDTH HEIGHT} of the part that it grows out of
    variable starts {}
    # W to the box {LEFT TOP RIGHT BOTTOM} that it grows out of
    variable froms {}
    # A card that grows out of a part has a cover over what is in it, so no word is cut
    # while the card is small: milliseconds for its fade, and the part of the way of the
    # card at which it can go
    variable veil 90
    variable bare 0.5
    variable there {}
    variable still 0
    # The press on a handle: its y, the place of the sheet, and the time and the y
    # of a moment before, for the speed
    variable grip {}
    # 1 for a card that a finger pushed away: it goes on with no soft start
    variable thrown 0
    variable pulled 0
    variable back ""
}

proc motion::begin {} {
    variable puts {}
    variable putting ""
    variable sizes {}
    variable grows {}
    variable cards {}
    variable came {}
    variable starts {}
    variable froms {}
    variable thrown 0
    variable plain {}
    variable slow 0
    variable there {}
    variable going {}
    variable grip {}
    variable soft
    variable softout
    variable in
    variable out
    variable turn
    variable far
    variable fade
    variable step
    variable steps
    variable side
    variable lift
    variable veil
    # The type of the widget is in the rules of a shadow, or that of Frame.card is
    # the stronger one.
    set css "
        .m-in { transition: translate ${in}ms cubic-bezier(0.25, 0.8, 0.2, 1), opacity ${fade}ms ease-out, box-shadow 140ms linear [expr {$in - 140}]ms; }
        .m-out { transition: translate ${out}ms cubic-bezier(0.5, 0, 0.8, 0.7), opacity ${fade}ms ease-in; }
        .m-soft, .m-soft * { transition: opacity ${soft}ms ease-out, translate ${soft}ms cubic-bezier(0.2, 0.7, 0.2, 1), color ${soft}ms ease-out, box-shadow [expr {$soft / 2}]ms linear [expr {$soft / 2}]ms; }
        .m-softout, .m-softout * { transition: opacity ${softout}ms ease-in, translate ${softout}ms ease-in, color ${softout}ms ease-in, box-shadow [expr {$softout / 3}]ms linear; }
        .m-thin { translate: 0px ${lift}px; }
        Frame.m-thin { box-shadow: 0 2px 10px rgba(0,0,0,0); }
        .m-thin, .m-thin * { opacity: 0; }
        .m-soft Text, .m-softout Text { opacity: 1; background: transparent; }
        .m-thin Text { opacity: 1; background: transparent; color: transparent; }
        .m-side { translate: -${side}px 0px; }
        .m-lift { translate: 0px ${lift}px; }
        Frame.m-under.m-thin { translate: 0px -${lift}px; }
        .m-gone { opacity: 0; }
        .m-cover { transition: opacity ${veil}ms linear; }
        Frame.m-bare { border-color: transparent; box-shadow: none; }
        .m-turn { transition: translate ${turn}ms cubic-bezier(0.2, 0.7, 0.2, 1); }
        .m-right { translate: ${far}px 0px; }
        .m-left { translate: -${far}px 0px; }
        Frame.m-flat, Button.m-flat { box-shadow: none; }"
    for {set i 1} {$i <= $steps} {incr i} { append css "\n        .m-low$i { translate: 0px [expr {$i * $step}]px; }" }
    ztk::style add $css
    # The setting can change while the app runs, and has no event.
    bind . <FocusIn> {+motion::Setting}
    variable still ""
    Setting
}

proc motion::Now {} { clock milliseconds }
# 1 when this ztk can run a script with the next picture
namespace eval motion { variable pictures [expr {![catch { ztk::animate cancel [ztk::animate next list] }]}] }
# SCRIPT runs with the next picture of the screen. Each motion of the app makes its
# steps with this, and with nothing else, so all of them go with the screen and none
# with a timer of its own. A ztk that has no `ztk::animate next` yet gets a timer of
# 12 ms. Gives a name for `unsoon`.
proc motion::soon {script} {
    variable pictures
    if {$pictures} { return [ztk::animate next [list motion::Picture $script]] }
    after 12 $script
}
# ztk adds the time of the picture as the last word. The steps ask `Now` for it.
proc motion::Picture {script ms} { uplevel #0 $script }
proc motion::unsoon {id} {
    if {$id eq ""} return
    if {[string match after#* $id]} { after cancel $id } else { catch { ztk::animate cancel $id } }
}

# A part that gets another place or size with one layout glides there, and does not
# jump: `put W FORM ?place options?` places W as `place` does. When FORM is another
# than at the last call, W goes from where it stands to the new place in the time of
# `grow`, or of `rise` for a way of more than 100 points. With the same FORM it follows its place at once, as a part does that moves
# with the bar. The options name -x, -y, and -anchor, and a -width or -height of {}
# is the size that W asks for.
proc motion::put {w form args} {
    variable puts
    variable putting
    set old [expr {[dict exists $puts $w] ? [dict get $puts $w] : ""}]
    # A part that somebody took from the screen begins anew: it has no place to
    # glide from, and a glide that waited for its first step would never come.
    if {$old ne "" && [winfo manager $w] ne "place"} { set old ""; dict unset puts $w }
    if {$old ne "" && [dict get $old form] eq $form} {
        # The same form: it follows its place, also in the middle of a glide.
        dict set puts $w to $args
        if {[dict get $old from] eq ""} { Put $w }
        return
    }
    dict set puts $w [dict create form $form to $args off {0 0 0 0} since 0 seen 0 long 0 steps 0 from "" held "" ride [expr {$old eq "" ? 0 : [dict get $old ride]}]]
    if {$old eq "" || [less] || ![winfo ismapped $w]} { Put $w; return }
    # It stays where it stands until the next step. Only then is the size that it
    # asks for in its new form known, and the way begins with a picture of its start.
    dict set puts $w from [list [winfo x $w] [winfo y $w] [winfo width $w] [winfo height $w]]
    place $w -width [winfo width $w] -height [winfo height $w]
    if {$putting eq ""} { set putting [soon motion::Puts] }
}
# The start of a glide: from where W stands to its new place
proc motion::Start {w} {
    variable puts
    dict with puts $w {}
    dict set puts $w from ""
    lassign [Box $w [dict get $to -anchor] {*}$from] x y
    lassign [Wants $w $to] width height
    set off [list [expr {$x - [dict get $to -x]}] [expr {$y - [dict get $to -y] - $ride}] [expr {[lindex $from 2] - $width}] [expr {[lindex $from 3] - $height}]]
    if {[tcl::mathfunc::max {*}[lmap o $off { expr {abs($o)} }]] >= 3} {
        variable grow
        variable rise
        # A long way takes the time of a page that opens.
        dict set puts $w long [expr {hypot([lindex $off 0], [lindex $off 1]) > 100 ? $rise : $grow}]
        dict set puts $w off $off
        dict set puts $w since [Now]
        dict set puts $w seen [Now]
    }
}
# The point of the anchor of a box
proc motion::Box {w anchor x y width height} {
    set across [expr {[string match *e $anchor] ? 1 : $anchor in {n s center} ? 0.5 : 0}]
    set down [expr {[string match s* $anchor] ? 1 : $anchor in {w e center} ? 0.5 : 0}]
    list [expr {$x + $across * $width}] [expr {$y + $down * $height}]
}
# The size that the options ask for
proc motion::Wants {w options} {
    set width [dict getdef $options -width ""]
    set height [dict getdef $options -height ""]
    list [expr {$width eq "" ? [winfo reqwidth $w] : $width}] [expr {$height eq "" ? [winfo reqheight $w] : $height}]
}
proc motion::Put {w} {
    variable puts
    dict with puts $w {}
    if {$since} {
        # A slow picture takes no time from the way, so it does not jump over a part of it.
        incr since [Slow $seen $long]
        dict set puts $w since $since
        dict set puts $w seen [Now]
    }
    set left [expr {$since ? max(0, 1 - ([Now] - $since) / double($long)) ** 3 : 0}]
    # A clock that stands still must not hold a part on its way for ever.
    if {$since} { dict set puts $w steps [expr {$steps + 1}] }
    if {$left == 0 || [dict get $puts $w steps] > 200} {
        dict set puts $w since 0
        dict set puts $w steps 0
        place $w {*}$to -y [expr {[dict get $to -y] + $ride}]
        return 0
    }
    lassign $off dx dy dw dh
    lassign [Wants $w $to] width height
    set at [list -x [expr {round([dict get $to -x] + $dx * $left)}] -y [expr {[dict get $to -y] + round($ride) + round($dy * $left)}]]
    # A side that keeps its length keeps its option, so the part can still ask for it.
    if {abs($dw) >= 3} { lappend at -width [expr {round($width + $dw * $left)}] }
    if {abs($dh) >= 3} { lappend at -height [expr {round($height + $dh * $left)}] }
    place $w {*}$to {*}$at
    return 1
}
proc motion::Puts {} {
    variable puts
    variable putting ""
    set more 0
    dict for {w p} $puts {
        if {![winfo exists $w]} { dict unset puts $w; continue }
        if {[winfo manager $w] ne "place"} { dict unset puts $w; continue }
        if {[dict get $p from] ne ""} { Start $w; incr more [Put $w]; continue }
        if {[dict get $p since]} { incr more [Put $w] }
    }
    if {$more} { set putting [soon motion::Puts] }
}
# W rides on a part that moves, such as the bar: OFF points under its place. 0 for a
# part that `put` does not place.
proc motion::ride {w off} {
    variable puts
    if {![dict exists $puts $w]} { return 0 }
    dict set puts $w ride $off
    lassign [dict get $puts $w from] x y width height
    if {$x eq ""} { Put $w; return 1 }
    # It waits for its first step. The part below it can grow in that time, so it goes
    # along from the first call on, and nothing covers it.
    set held [dict get $puts $w held]
    dict set puts $w held $off
    if {$held ne "" && $held != $off} {
        set by [expr {$off - $held}]
        dict set puts $w from [list $x [expr {$y + $by}] $width $height]
        place $w -y [expr {[dict get [place info $w] -y] + $by}]
    }
    return 1
}
# The -y of the place that W has, or that it is on its way to
proc motion::goal {w} {
    variable puts
    if {[dict exists $puts $w]} { return [dict get $puts $w to -y] }
    dict get [place info $w] -y
}
# W leaves the screen: its next place is a new start, with no way to it
proc motion::unput {w} { variable puts; dict unset puts $w; place forget $w }

# 1 when the system asks for no motion
proc motion::less {} { ztk::animate reduce }

# The rows W of a card are new: they come in from the right for a page that is
# deeper (WAY 1), and from the left for the way back (WAY -1), as on a phone.
proc motion::turn {w way} {
    variable turn
    if {[less] || ![winfo exists $w]} return
    set away [expr {$way > 0 ? "m-right" : "m-left"}]
    ztk::class $w add $away
    update idletasks
    ztk::class $w add m-turn
    ztk::class $w remove $away
    after [expr {$turn + 60}] [list motion::Turned $w [winfo id $w]]
}
proc motion::Turned {w id} { if {[winfo exists $w] && [winfo id $w] eq $id} { ztk::class $w remove m-turn } }

proc motion::Setting {} {
    variable still
    variable chart
    set new [less]
    if {$new eq $still} return
    set still $new
    set ::chart::glides [expr {!$still}]
    ::lookout::chart glide [expr {$still ? 0 : $chart / 1000.0}]
}

# 1 for a card that fades. ztk fades each part of it by itself, so the style has
# a rule for all of them, and the text of a report fades by its color.
proc motion::Soft {w form} { variable way; variable plain; expr {$form eq "card" || ($form ni {fade from} && ($way eq "soft" || $w in $plain))} }
proc motion::Grows {w form} { variable way; variable plain; expr {$form eq "from" || ($way eq "grow" && $form ni {fade card} && $w ni $plain)} }

# Counts the pictures of the card W for MS milliseconds, and says then if the
# computer is slow. The first one also makes the card, so it does not count.
proc motion::Measure {w ms} { soon [list motion::Count $w [Now] [Now] 0 $ms] }

proc motion::Count {w start last n ms} {
    variable heavy
    variable slow
    set now [Now]
    if {$n == 0} { set start $now }
    if {[winfo exists $w] && $now - $start < $ms} { soon [list motion::Count $w $start $now [incr n] $ms]; return }
    if {$n > 0} { set slow [expr {($now - $start) / double($n) > $heavy}] }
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
    # The way begins with its first step, and not here: the layout that asked for it
    # takes time, and that time was a third of the way in the first picture.
    dict set grows $w [list $now $to [Now] $script [Now] 1]
    unsoon $ticks
    set ticks [soon motion::Tick]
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
        lassign [dict get $grows $w] from to t script seen fresh
        if {$fresh == 1} { set t [Now] } else { incr t [Slow $seen $grow] }
        dict set grows $w [list $from $to $t $script [Now] 0]
        set left [expr {max(0, 1 - ([Now] - $t) / double($grow)) ** 3}]
        dict set sizes $w [lmap a $from b $to { expr {round($b + ($a - $b) * $left)} }]
        if {$left == 0} { dict unset grows $w }
        Sized $w $script
    }
    if {[dict size $grows]} { set ticks [soon motion::Tick] }
}

# The milliseconds that do not count: what the last picture took more than a sixth
# of LONG, the time of the whole way
proc motion::Slow {seen long} { expr {max(0, [Now] - $seen - $long / 6)} }

proc motion::near {script} {
    variable near
    variable chart
    if {[less]} { {*}$script; return }
    ::lookout::chart glide [expr {$near / 1000.0}]
    {*}$script
    ::lookout::chart glide [expr {$chart / 1000.0}]
    set ::chart::coast [expr {[chart::Now] + $near}]
    variable until [expr {[Now] + $near}]
}

# 1 while the edges of W move
proc motion::grows {w} { variable cards; dict exists $cards $w }

proc motion::busy {} {
    variable cards
    variable grows
    variable going
    expr {[dict size $cards] + [dict size $grows] + [dict size $going] > 0}
}

proc motion::here {w} { variable going; expr {[winfo exists $w] && ![dict exists $going $w]} }

# The class of W outside of its place
proc motion::Away {w form} {
    variable step
    variable steps
    if {[Soft $w $form]} { return m-thin }
    switch $form { fade { return m-gone } side { return m-side } lift { return m-lift } }
    set high [expr {[winfo height $w] > 1 ? [winfo height $w] : [winfo reqheight $w]}]
    return m-low[expr {min($steps, max(1, int(ceil($high / double($step)))))}]
}

proc motion::from {w part} {
    variable froms
    variable came
    if {![winfo exists $part] || ![winfo ismapped $part]} return
    set x [expr {[winfo rootx $part] - [winfo rootx .]}]
    set y [expr {[winfo rooty $part] - [winfo rooty .]}]
    dict set froms $w [list $x $y [expr {$x + [winfo width $part]}] [expr {$y + [winfo height $part]}]]
    if {[dict exists $came $w]} { dict set came $w from }
}

# The box {LEFT TOP RIGHT BOTTOM} of W with the options AT of `place`
proc motion::Bounds {w at} {
    set wide [dict get $at -width]
    set high [dict get $at -height]
    if {$wide eq ""} { set wide [winfo reqwidth $w] }
    if {$high eq ""} { set high [winfo reqheight $w] }
    set x [dict get $at -x]
    set y [dict get $at -y]
    switch [dict get $at -anchor] {
        n { set x [expr {$x - $wide / 2}] }
        ne { incr x -$wide }
        se { incr x -$wide; incr y -$high }
        sw { incr y -$high }
    }
    list $x $y [expr {$x + $wide}] [expr {$y + $high}]
}

# Milliseconds for the way of W. A card is small, so it needs less.
proc motion::Time {w to} {
    variable rise
    variable shrink
    set ms [expr {$to > 0 ? $rise : $shrink}]
    expr {$w eq ".menucard" ? $ms * 2 / 3 : $ms}
}

proc motion::in {w form {from ""}} {
    variable froms
    if {[dict exists $froms $w]} { set form from }
    variable starts
    # Its size now, as the part goes when W is there.
    if {$from eq ""} { dict unset starts $w } elseif {[size $from] ne ""} { dict set starts $w [size $from] }
    ztk::class $w [expr {$form eq "line" ? "add" : "remove"}] m-under
    variable came
    variable way
    variable slow
    variable plain
    set new [expr {![dict exists $came $w]}]
    if {$new} {
        set plain [lsearch -all -inline -not -exact $plain $w]
        if {$slow} { lappend plain $w }
        if {$form ne "fade" && ![less]} { Measure $w 200 }
    }
    if {[Grows $w $form]} {
        dict set came $w $form
        if {$new && $form eq "from"} { Cover $w }
        Rise $w $new
        return
    }
    # A window that turned can have another form of it.
    dict set came $w $form
    if {!$new} return
    if {[less]} return
    # One frame has it outside, and from there it moves. A slow screen shows each
    # frame, so a soft one is thin before the first.
    if {[Soft $w $form]} { ztk::class $w add m-thin }
    update idletasks
    set away [Away $w $form]
    ztk::class $w add $away
    if {$form eq "fade"} { Flat $w }
    update idletasks
    ztk::class $w add [expr {[Soft $w $form] ? "m-soft" : "m-in"}]
    ztk::class $w remove $away
    if {[Soft $w $form]} {
        variable soft
        after [expr {$soft + 60}] [list motion::Calm $w [winfo id $w]]
    }
}

# The fade is over. A new color, as at night, comes at once in all parts.
proc motion::Calm {w id} { if {[here $w] && [winfo id $w] eq $id} { ztk::class $w remove m-soft } }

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
    variable softout
    if {![here $w]} return
    dict set going $w $script
    if {[less] || ![dict exists $came $w] || ![winfo ismapped $w]} { end $w; return }
    set form [dict get $came $w]
    variable way
    if {[Grows $w $form]} {
        if {[string match $w.* [focus]]} { focus . }
        Free $w
        if {$form eq "from"} { Cover $w 1 }
        Fall $w
        return
    }
    set soft [Soft $w $form]
    if {$form eq "lift" && !$soft} { end $w; return }
    if {[string match $w.* [focus]]} { focus . }
    Free $w
    foreach c {m-in m-soft} { ztk::class $w remove $c }
    ztk::class $w add [expr {$soft ? "m-softout" : "m-out"}]
    if {$form eq "fade"} { ztk::class $w add m-flat }
    ztk::class $w add [Away $w $form]
    after [expr {$soft ? $softout : $out}] [list motion::Over $w [winfo id $w]]
}

# A press on W and its parts goes to the chart from now on.
proc motion::Free {w} {
    foreach c [winfo children $w] { Free $c }
    bindtags $w {LookoutChart all}
}

# One card changes into another: what is in W fades, and then W is gone. The card that
# comes has the place of W, and lies below it.
proc motion::melt {w} {
    variable going
    variable veil
    if {![here $w]} return
    dict set going $w ""
    if {[less]} { end $w; return }
    if {[string match $w.* [focus]]} { focus . }
    Free $w
    ztk::class $w add m-bare
    Cover $w 1
    after [expr {$veil + 20}] [list motion::Over $w [winfo id $w]]
}

# The cover over what is in W. With SOFT it fades in. One cover fades, and not each of
# the many parts in W, so it is light for a slow computer, and nothing shows through.
proc motion::Cover {w {soft 0}} {
    if {[less] || [winfo exists $w.cover]} return
    frame $w.cover
    ztk::class $w.cover add cover
    if {$soft} { ztk::class $w.cover add m-gone }
    # Larger than the card, which cuts it off: the edge of the card moves first, and a
    # line of words showed there.
    place $w.cover -x 0 -y 0 -relwidth 1 -relheight 1 -width 60 -height 60
    if {!$soft} return
    update idletasks
    ztk::class $w.cover add m-cover
    ztk::class $w.cover remove m-gone
}
proc motion::Uncover {w} {
    variable veil
    if {![winfo exists $w.cover] || "m-gone" in [ztk::class $w.cover]} return
    ztk::class $w.cover add m-cover
    ztk::class $w.cover add m-gone
    after [expr {$veil + 20}] [list motion::Uncovered $w.cover [winfo id $w.cover]]
}
proc motion::Uncovered {w id} { if {[winfo exists $w] && [winfo id $w] eq $id} { destroy $w } }

# The label W goes from the middle X0 Y0 to the point that the command TO gives, with
# the part of the way, 0 to 1, and with 1 when W has to go along with that point still.
# TO gives nothing when there is no way any more. DONE runs at the end.
proc motion::fly {w x0 y0 to {done ""} {id ""}} {
    # A second press can make W anew while this way still runs: that one is not ours.
    if {![winfo exists $w]} return
    if {$id eq ""} { set id [winfo id $w] } elseif {[winfo id $w] ne $id} return
    lassign [{*}$to] x y p on
    if {$y eq ""} { destroy $w; uplevel #0 $done; return }
    place $w -anchor center -x [expr {round($x0 + ($x - $x0) * $p)}] -y [expr {round($y0 + ($y - $y0) * $p)}]
    raise $w
    if {$p >= 1 && $on ne 1} { uplevel #0 $done; return }
    soon [list motion::fly $w $x0 $y0 $to $done $id]
}
# The part of the way that W has behind it, 1 at its place
proc motion::part {w} { variable cards; expr {[dict exists $cards $w] ? [dict getdef [dict get $cards $w] part [dict get $cards $w from]] : 1.0} }

proc motion::Over {w id} { if {[winfo exists $w] && [winfo id $w] eq $id} { end $w } }

proc motion::end {w} {
    variable came
    variable going
    variable cards
    variable froms
    # A part that is not made yet keeps its start.
    if {[dict exists $came $w]} { dict unset froms $w }
    dict unset came $w
    dict unset cards $w
    variable thrown 0
    if {![dict exists $going $w]} return
    set script [dict get $going $w]
    dict unset going $w
    destroy $w
    uplevel #0 $script
}

# ---- The chart

proc motion::go {args} {
    variable until
    variable chart
    if {![less]} { set until [expr {[Now] + $chart}] }
    ::lookout::chart go {*}$args
}

proc motion::slide {dx dy} {
    variable until
    # The core moves the chart from where it is, and that is not the end yet.
    set wait [expr {$until - [Now]}]
    if {$wait > 0} { after $wait [list motion::slide $dx $dy]; return }
    # The point that comes to the middle
    ::lookout::chart place [expr {[winfo width .chart] / 2.0 - $dx}] [expr {[winfo height .chart] / 2.0 - $dy}] -command [list motion::Slid $dx $dy]
}

proc motion::Slid {dx dy status {at ""}} {
    if {$status eq "ok" && $at ne ""} { go {*}$at } else { ::lookout::chart pan $dx $dy }
}

# ---- A card that grows
#
# Only its edges move, so its corners stay round and nothing in it is scaled or
# fades. The row that takes the free height is as high as at the end from the
# first picture on, so no picture lays the rows out again: they come into view as
# behind a curtain. In the form "line" the lower row moves with the edge: the buttons
# are at the foot of the card in each picture, and only the free row gets higher.

# W has its place for the end now. A new one in the middle of the way is the new end.
proc motion::Rise {w new} {
    variable cards
    variable going
    set at [place info $w]
    if {[dict exists $cards $w]} {
        # The screen gave no new place: it is the one of the last picture.
        if {$at eq [dict get $cards $w last]} return
        Thaw $w
        dict set cards $w place $at
        Freeze $w
        # The new place, at the part of the last picture. The time goes on only in
        # Step, which leaves a slow picture out: with the time of now here, the page
        # was too far after many new rows, and the next picture took it back.
        Edge $w [dict getdef [dict get $cards $w] part ""]
        return
    }
    if {!$new || [less]} return
    dict set cards $w [dict create place $at from 0.0 to 1.0 since [Now] seen [Now] last "" row "" fresh 1]
    Freeze $w
    Edge $w 0.0
    Next $w
}

# The place that W has at the end
proc motion::at {w} {
    variable cards
    expr {[dict exists $cards $w] ? [dict get $cards $w place] : [place info $w]}
}

# 1 while W grows out of a part, to a place with this X and WIDTH
proc motion::goes {w x width} {
    variable cards
    variable came
    if {![dict exists $cards $w] || [dict getdef $came $w ""] ne "from"} { return 0 }
    set at [dict get $cards $w place]
    expr {[dict get $at -x] == $x && [dict get $at -width] eq $width}
}

proc motion::Bottom {at} { expr {[dict get $at -y] + ([dict get $at -anchor] eq "sw" ? 0 : [dict get $at -height])} }

proc motion::Fall {w} {
    variable cards
    set part 1.0
    # A card on its way has its next step already. A second one is double the work.
    set waits [dict exists $cards $w]
    if {$waits} { set part [Part $w] } else {
        dict set cards $w [dict create place [place info $w] row "" last ""]
        Freeze $w
    }
    dict set cards $w from $part
    dict set cards $w to 0.0
    dict set cards $w since [Now]
    dict set cards $w seen [Now]
    if {!$waits} { Next $w }
}

proc motion::Next {w} { soon [list motion::Step $w [winfo id $w]] }

proc motion::Step {w id} {
    variable cards
    variable rise
    variable shrink
    variable came
    if {![winfo exists $w] || [winfo id $w] ne $id || ![dict exists $cards $w]} return
    dict with cards $w {}
    # The way begins with the first picture that shows the page, and not when the page
    # was made: its rows take time, and that time was a third of the way in one picture.
    if {[dict exists $cards $w fresh]} {
        dict unset cards $w fresh
        dict set cards $w since [Now]
    } else {
        dict set cards $w since [expr {$since + [Slow $seen [Time $w $to]]}]
    }
    dict set cards $w seen [Now]
    Edge $w
    if {[Part $w] != [dict get $cards $w to]} { Next $w; return }
    if {[dict get $cards $w to] == 0} { end $w; return }
    Thaw $w
    place $w {*}[dict get $cards $w place]
    dict unset cards $w
    if {[dict get $came $w] eq "line"} pick::Scroll
}

# The part of the way, from 0 to 1, with a soft end, and a soft start for the way
# back.
proc motion::Part {w} {
    variable cards
    variable rise
    variable shrink
    dict with cards $w {}
    set t [expr {min(1.0, ([Now] - $since) / double([Time $w $to]))}]
    if {$t == 1} { return $to }
    variable thrown
    set e [expr {$to > 0 || $thrown ? 1 - (1 - $t) ** 3 : $t < .5 ? 2 * $t * $t : 1 - 2 * (1 - $t) ** 2}]
    expr {$from + ($to - $from) * $e}
}

# Puts W at its part of the way, or at the part P. A card on the bar starts behind it, and one that
# covers the bar starts as the bar. A card beside its object opens from its top,
# and one of the line at the top starts as that line.
proc motion::Edge {w {p ""}} {
    variable cards
    variable came
    variable small
    variable starts
    set at [dict get $cards $w place]
    if {$p eq ""} { set p [Part $w] }
    dict set cards $w part $p
    if {[dict get $came $w] eq "from"} {
        variable froms
        lassign [lmap a [dict get $froms $w] b [Bounds $w $at] { expr {round($a + ($b - $a) * $p)} }] left top right bottom
        place $w -anchor nw -x $left -y $top -width [expr {max(1, $right - $left)}] -height [expr {max(1, $bottom - $top)}]
        variable bare
        # What is in the card shows when nearly all of its width is there: no word is cut.
        lassign [Bounds $w $at] left2 - right2
        if {$p >= $bare && ($right2 - $left2) - ($right - $left) <= 36 && [dict get $cards $w to] == 1} { Uncover $w }
        dict set cards $w last [place info $w]
        return
    }
    if {[dict get $came $w] eq "line"} {
        # The corner at the left stays, and the other one goes.
        set first [dict getdef $starts $w {120 40}]
        lassign [lmap a $first b [list [dict get $at -width] [dict get $at -height]] { expr {max(1, round($a + ($b - $a) * $p))} }] wide high
        pick::arrow $p
        screen::Carry $wide $high
        dict set cards $w last [place info $w]
        return
    }
    set high [dict get $at -height]
    set top [expr {[dict get $at -y] - ([dict get $at -anchor] eq "sw" ? $high : 0)}]
    set end [expr {$top + $high}]
    set first $top
    # The bar as it stood when the way began. It often closes in the same pictures, and
    # a start that went down with it took the page back for a picture.
    if {![dict exists $cards $w bar]} { dict set cards $w bar [expr {[winfo manager .bar] ne "" ? [winfo y .bar] : ""}] }
    set bar [dict get $cards $w bar]
    if {[dict get $came $w] ne "lift" && $bar ne ""} { set first [expr {max($top, min($bar + 2, $end - $small + 48))}] }
    set last [expr {$bar ne "" && $end > $bar + 2 ? $end : $first + $small}]
    # A sheet stands on the bar: its foot keeps its place from the first picture on,
    # and only its top edge moves.
    if {[dict get $came $w] eq "sheet"} { set last $end; set first [expr {max($top, $end - $small)}] }
    set y [expr {round($first + ($top - $first) * $p)}]
    set h [expr {max(1, round($last + ($end - $last) * $p) - $y)}]
    place $w -anchor nw -y $y -height $h
    dict set cards $w last [place info $w]
}

# The rows of W that take the free height keep the height of the end.
proc motion::Freeze {w} {
    variable cards
    variable came
    if {[dict getdef $came $w ""] eq "line"} {
        # The first column has all the room but that of the scroll bar beside it.
        set beside 0
        foreach c [grid slaves $w] {
            set at [grid info $c]
            if {[dict get $at -column] > 0} { set beside [expr {max($beside, [winfo reqwidth $c] + [::tcl::mathop::+ {*}[dict get $at -padx]])}] }
        }
        grid columnconfigure $w 0 -weight 0 -minsize [expr {[dict get $cards $w place -width] - 2 - $beside}]
        return
    }
    set row ""
    lassign [grid size $w] columns rows
    if {[dict getdef $came $w ""] eq "from"} {
        # The columns have the width of the end from the first picture on.
        lassign [Bounds $w [dict get $cards $w place]] left top right bottom
        set room [expr {$right - $left - 2}]
        set cols {}
        for {set i 0} {$i < $columns} {incr i} {
            if {[grid columnconfigure $w $i -weight] > 0} { lappend cols $i; continue }
            set most 0
            foreach c [grid slaves $w -column $i] {
                set info [grid info $c]
                if {[dict get $info -columnspan] > 1} continue
                set pad [dict get $info -padx]
                set most [expr {max($most, [winfo reqwidth $c] + [lindex $pad 0] + [lindex $pad end])}]
            }
            incr room -$most
        }
        foreach i $cols { grid columnconfigure $w $i -weight 0 -minsize [expr {max(1, $room / [llength $cols])}] }
        dict set cards $w cols $cols
    }
    set free [dict get $cards $w place -height]
    if {$free eq ""} { set free [winfo reqheight $w] }
    for {set i 0} {$i < $rows} {incr i} {
        if {[grid rowconfigure $w $i -weight] > 0} { lappend row $i; continue }
        set high 0
        foreach c [grid slaves $w -row $i] {
            if {[dict get [grid info $c] -rowspan] > 1} continue
            set pad [dict get [grid info $c] -pady]
            set high [expr {max($high, [winfo reqheight $c] + [lindex $pad 0] + [lindex $pad end])}]
        }
        incr free -$high
    }
    dict set cards $w row $row
    if {$row eq ""} return
    foreach i $row { grid rowconfigure $w $i -weight 0 -minsize [expr {max(1, ($free - 2) / [llength $row])}] }
    # A part that scrolls can hold more than fits. It asks for no height on the way, or
    # the row is higher than at the end, and the last picture jumps.
    foreach i $row { foreach c [Scrolls $w $i] { flex propagate $c 0; $c configure -height 1 } }
}

# The parts in the row ROW of W that have rows of their own and scroll
proc motion::Scrolls {w row} { lmap c [grid slaves $w -row $row] { if {[winfo class $c] ne "Frame" || [flex slaves $c] eq ""} continue; set c } }

proc motion::Thaw {w} {
    variable cards
    foreach i [dict getdef [dict get $cards $w] cols ""] { grid columnconfigure $w $i -weight 1 -minsize 0 }
    set row [dict get $cards $w row]
    foreach i $row {
        grid rowconfigure $w $i -weight 1 -minsize 0
        foreach c [Scrolls $w $i] { flex propagate $c 1; $c configure -height 0 }
    }
    variable came
    if {[dict getdef $came $w ""] eq "line"} { grid columnconfigure $w 0 -weight 1 -minsize 0 }
}

# ---- A finger pulls a sheet down

proc motion::pull {handles w command {stretch ""}} {
    foreach h $handles {
        bind $h <Button-1> [list motion::Grip $w %Y]
        bind $h <B1-Motion> [list motion::Pull $w %Y $stretch]
        bind $h <ButtonRelease-1> [list motion::Let $w %Y $command $stretch [expr {$h eq [lindex $handles 0]}]]
    }
}

proc motion::Grip {w y} {
    variable grip {}
    variable thrown 0
    variable came
    variable back
    if {![here $w] || ![dict exists $came $w] || [dict get $came $w] ni {sheet line from}} return
    unsoon $back
    variable cards
    if {[dict exists $cards $w]} return
    set grip [list $y [dict get [place info $w] [expr {[dict get $came $w] eq "line" ? "-height" : "-y"}]] [Now] $y]
}

proc motion::Pull {w y {stretch ""}} {
    variable came
    variable grip
    variable pulled [Now]
    if {$grip eq "" || ![here $w]} return
    lassign $grip y0 top t last
    # The speed is that of the last part of the way.
    set now [Now]
    if {$now - $t > 80} { set grip [list $y0 $top $now $y] }
    if {[dict get $came $w] eq "line"} {
        set high [expr {max(40, min([{*}$stretch most], $top + $y - $y0))}]
        screen::Carry [dict get [place info $w] -width] $high
        return
    }
    place $w -y [expr {$top + max(0, $y - $y0)}]
}

proc motion::Let {w y command {stretch ""} {closes 0}} {
    variable came
    variable grip
    variable part
    variable speed
    if {$grip eq "" || ![here $w]} return
    lassign $grip y0 top t last
    set grip {}
    set way [expr {$y - $y0}]
    set fast [expr {($y - $last) * 1000.0 / max(16, [Now] - $t)}]
    if {[dict get $came $w] eq "line"} {
        # $top is its height at the start of the pull.
        if {abs($way) < 6} { if {$closes} { {*}$command } else { screen::layout }; return }
        set up [expr {$way < -$part * $top || ($way < -16 && $fast < -$speed)}]
        set tall [{*}$stretch tall]
        if {$up && !$tall} {
            variable thrown 1
            {*}$command
            return
        }
        set to [{*}$stretch [expr {$up ? 0 : $way > 24 || $tall}]]
        # It goes on with the speed of the finger, and gets slower to its end.
        variable out
        set left [expr {$to - [winfo height $w]}]
        Stretch $w [winfo height $w] $to [Now] [expr {$fast * $left > 0 ? min(420, max(140, 3000 * $left / $fast)) : $out}]
        return
    }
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
    set back [soon [list motion::Back $w $top $way $since]]
}

# The lower edge goes to its place after a pull.
proc motion::Stretch {w from to since long} {
    variable back
    if {![here $w]} return
    set left [expr {[less] ? 0 : max(0, 1 - ([Now] - $since) / double($long))}]
    set high [expr {round($to + ($from - $to) * $left ** 3)}]
    screen::Carry [dict get [place info $w] -width] $high
    if {$left == 0} { set back ""; screen::layout; return }
    set back [soon [list motion::Stretch $w $from $to $since $long]]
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
