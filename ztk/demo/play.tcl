# Plays a demo of Lookout by itself.
#
#   lookout demo/play.tcl demo/annapolis.demo ?-again? ?-finger|-mouse? ?-size WIDTHxHEIGHT? ?CHART ...?
#
# The app starts as always, and this script then uses it as a person does: each
# finger goes through ztk::inject, so the hit test and the gestures are the real
# ones. A soft circle shows the finger. A wide window gets a mouse and a pointer
# in its place. With -again the demo begins again at its end. A real touch, a
# click, or a key stops the demo, and the app goes on with the settings that the
# person had before it.
#
# It is no part of the app: the folder app/ has none of it. So a person who opens
# Lookout never meets the boat and the ship of a demo, which are not real.
#
# demo/README.md has the steps of a demo. It is no program: a word that is no step
# is an error.

namespace eval demo {
    # The time of the demo in milliseconds. All of the player reads it here, so a
    # film can later give each frame its own time.
    proc Now {} { clock milliseconds }

    variable again 0
    variable steps {}
    variable playing 0
    variable line 0
    # 1 while an event comes from the demo
    variable own 0
    # 1 while no finger is under way, so the screen can come to rest
    variable still 0
    # The fingers on the glass: ID to {X Y}
    variable down {}
    variable next ""
    variable clients {}
    variable server ""
    variable sail ""
    variable way {}
    # The meters of the way behind the boat, its speed in m/s, and when that was
    variable gone 0
    variable speed {0 0 0 1}
    variable since 0
    variable depth ""
    # The points of the way as the file has them, and {METERS DEPTH ...} when the file says
    # the depths
    variable points {}
    variable depths {}
    # The made-up ship: its number, name, start, course, and speed in m/s, and when it was
    # there. Then when it said its place and its name.
    variable ship {}
    variable told {0 0}
    # The place where a finger made a ripple, until its mark shows
    variable marked {}
    # 0 in the first round, and one more with each new one
    variable round 0
    variable words {start 3 way {} depths {} boat 2 speed 2 ship {3 4} back 1 move 3 zoom 2 tap {1 2} try 1 swipe 2 wait 1}
    # finger or mouse, or "" for the one that fits the window
    variable form ""
    variable pointer {}
    # The settings of the person
    variable mine {}
    # So long the charts of the first view may take, in milliseconds. A small computer
    # that was off needs a minute for the charts of a whole country.
    variable patience 180000
    # 1 when they were there
    variable ready 0
    # What the chart has in the middle of the first view, or "" with no answer yet
    variable found ""
}

proc demo::Read {file} {
    variable words
    set f [open $file]
    fconfigure $f -encoding utf-8
    set text [read $f]
    close $f
    set n 0
    set out {}
    set points 0
    foreach line [split $text \n] {
        incr n
        set line [string trim $line]
        if {$line eq "" || [string index $line 0] eq "#"} continue
        if {![string is list $line]} { error "$file, line $n: the quotes do not match" }
        set only [expr {[lindex $line 0] in {finger mouse} ? [lindex $line 0] : ""}]
        set args [lassign [lrange $line [expr {$only ne ""}] end] word]
        if {![dict exists $words $word]} { error "$file, line $n: no step \"$word\": must be [join [dict keys $words] {, }]" }
        set counts [dict get $words $word]
        set count [llength $args]
        if {$word eq "way"} { set points [expr {$count / 2}] }
        if {$word eq "depths" ? $count != $points : $counts ne "" ? $count ni $counts : $count < 4 || $count % 2} { error "$file, line $n: wrong count of words for \"$word\"" }
        if {$word eq "swipe" ? ![string is double -strict [lindex $args 1]] : 0} { error "$file, line $n: \"[lindex $args 1]\" is no number" }
        if {$word ni {tap try swipe} || ($word eq "tap" && $count == 2)} {
            # The last word of a ship is its name.
            foreach x [expr {$word eq "ship" ? [lrange $args 0 2] : $args}] { if {![string is double -strict $x]} { error "$file, line $n: \"$x\" is no number" } }
        }
        lappend out [list $n $only $word {*}$args]
    }
    return $out
}

# ---- The fingers

proc demo::Touch {what id x y} {
    variable own 1
    variable down
    # The circle would be the thing under the finger, so it is away for the press
    # and for the lift.
    if {$what ne "move"} {
        foreach i [dict keys $down] { if {[winfo exists .demofinger$i]} { place forget .demofinger$i } }
        update idletasks
    }
    variable marked
    if {$what eq "up"} { dict unset down $id } else { dict set down $id [list $x $y] }
    if {$what eq "down"} { dict set marked $id [expr {[Rippled $x $y] ? [list $x $y] : ""}] }
    try { ztk::inject . touch $what $id [expr {round($x)}] [expr {round($y)}] } finally { set own 0 }
    dict for {i at} $down { Circle $i {*}$at }
}

# 1 when a touch at this place makes a ripple of its own
proc demo::Rippled {x y} {
    expr {[info commands ::ripple::touch] ne "" && ![::motion::less] && [winfo containing [expr {[winfo rootx .] + round($x)}] [expr {[winfo rooty .] + round($y)}]] in {.chart .ripple}}
}

proc demo::Circle {id x y} {
    # The water shows the touch. The mark comes when the finger goes a longer way,
    # so that a person can follow it.
    variable marked
    set from [dict getdef $marked $id ""]
    if {$from ne ""} {
        if {hypot($x - [lindex $from 0], $y - [lindex $from 1]) < 40} return
        dict set marked $id ""
    }
    set w .demofinger$id
    if {![winfo exists $w]} {
        frame $w
        ztk::class $w add demofinger
    }
    place $w -x [expr {round($x)}] -y [expr {round($y)}] -width 30 -height 30 -anchor center
    raise $w
}

proc demo::Wait {ms} {
    set end [expr {[Now] + $ms}]
    while {[set left [expr {$end - [Now]}]] > 0} { Later [expr {round(min($left, 100))}] }
}

# The sign "Demo" covers no words. It stands below the compass, or at the next of
# its places that is free. On a screen at rest it goes to and fro with the card, as
# a thing that stands still leaves its shadow on some panels.
proc demo::Sign {} {
    if {![winfo exists .demomark]} return
    set wide [winfo reqwidth .demomark]
    set high [winfo reqheight .demomark]
    set all [winfo width .]
    set taken {}
    foreach w [winfo children .] {
        if {$w in {.chart .ripple .rest .splash} || [string match .demo* $w] || ![winfo ismapped $w]} continue
        set x [expr {[winfo rootx $w] - [winfo rootx .]}]
        set y [expr {[winfo rooty $w] - [winfo rooty .]}]
        dict set taken $w [list $x $y [expr {$x + [winfo width $w]}] [expr {$y + [winfo height $w]}]]
    }
    set places {}
    set card .bar
    if {[dict exists $taken .compass]} {
        lassign [dict get $taken .compass] x0 y0 x1 y1
        lappend places [list [expr {$x1 - $wide}] [expr {$y1 + 8}]]
    }
    lappend places [list [expr {$all - $wide - 12}] 12]
    if {[dict exists $taken $card]} {
        lassign [dict get $taken $card] x0 y0 x1 y1
        # The card at rest can be at the top, and then the sign is beside its scale.
        set above [expr {$y0 - $high - 8 < 4 ? [list [expr {$x1 + 8}] [expr {($y0 + $y1 - $high) / 2}]] : [list $x0 [expr {$y0 - $high - 8}]]}]
        # The scale stands above the left end of the card, so the sign has the right end too.
        set right [list [expr {$x1 - $wide}] [expr {$y0 - $high - 8}]]
        set places [expr {[info commands ::rest::state] ne "" && [::rest::state] eq "rest" ? [list $above $right {*}$places] : [list {*}$places $above $right]}]
    }
    lappend places [list [expr {($all - $wide) / 2}] 10] [list 12 12]
    foreach at $places {
        lassign $at x y
        # The compass can stand in the bar, and below that is no window.
        set free [expr {$x >= 0 && $y >= 0 && $x + $wide <= $all && $y + $high <= [winfo height .]}]
        dict for {w b} $taken {
            lassign $b x0 y0 x1 y1
            if {$x < $x1 && $x + $wide > $x0 && $y < $y1 && $y + $high > $y0} { set free 0; break }
        }
        if {$free} { place .demomark -x $x -y $y -anchor nw; return }
    }
    # A page over the whole window leaves no place, and there it stays.
    if {[winfo manager .demomark] eq ""} { place .demomark -x [lindex $places 0 0] -y [lindex $places 0 1] -anchor nw }
}

proc demo::Later {ms} {
    # A message that came meanwhile goes below the cover.
    if {[winfo exists .democover]} { raise .democover; raise .demomark }
    if {[winfo exists .splash]} { raise .splash }
    Sign
    variable next [after $ms [info coroutine]]
    yield
}

# Runs SCRIPT for each frame of MS milliseconds, with T from 0 to 1. A "stop" begins
# and ends softly. A "throw" begins softly and is still fast at its end, as a finger
# is that lets go: 1/MS of the way in each millisecond.
proc demo::Glide {ms how script} {
    upvar 1 t t
    set from [Now]
    while 1 {
        set u [expr {min(1.0, ([Now] - $from) / double($ms))}]
        set t [expr {$how eq "throw" ? $u * $u * (2 - $u) : $u * $u * (3 - 2 * $u)}]
        uplevel 1 $script
        if {$u >= 1} return
        Later 8
    }
}

# ---- The mouse

proc demo::Mouse {what x y {button 1}} {
    variable own 1
    variable pointer
    set pointer [list $x $y]
    set at [list [expr {round($x)}] [expr {round($y)}]]
    try {
        switch $what {
            press - release { ztk::inject . $what $button {*}$at }
            drag { ztk::inject . motion {*}$at -state 256 }
            default { ztk::inject . motion {*}$at }
        }
    } finally { set own 0 }
    if {![winfo exists .demopointer]} {
        image create icon demo-pointer -data "M2 2l0 17l4.500-4l3 7l3.500-1.500l-3-6.500l6 0z" -size 26 -stroke 1.500 -viewbox {0 0 24 24}
        label .demopointer -image demo-pointer
        ztk::class .demopointer add demopointer
    }
    # The tip is beside the place, so the arrow never is the thing that is pressed.
    place .demopointer -x [expr {[lindex $at 0] + 1}] -y [expr {[lindex $at 1] + 1}]
    raise .demopointer
}

# A hand brings the pointer to X Y.
proc demo::Bring {x y} {
    variable pointer
    if {$pointer eq ""} { set pointer [Hand] }
    lassign $pointer x0 y0
    set long [expr {hypot($x - $x0, $y - $y0)}]
    if {$long < 1} return
    Glide [expr {250 + 40 * sqrt($long)}] stop { Mouse move [expr {$x0 + ($x - $x0) * $t}] [expr {$y0 + ($y - $y0) * $t}] }
    Wait 150
}

proc demo::Is {what} {
    variable form
    expr {($form ne "" ? $form : $::screen::compact ? "finger" : "mouse") eq $what}
}

# ---- The chart

# A place as points of the whole world at ZOOM, with 256 points at zoom 0.
proc demo::World {lon lat zoom} {
    set size [expr {256 * 2 ** $zoom}]
    set s [expr {sin($lat * acos(-1) / 180)}]
    list [expr {($lon + 180) / 360 * $size}] [expr {(0.5 - log((1 + $s) / (1 - $s)) / (4 * acos(-1))) * $size}]
}

# How far LAT LON is from the middle of the chart, in points
proc demo::Away {lat lon} {
    lassign [::lookout::chart view] lon0 lat0 zoom
    lassign [World $lon0 $lat0 $zoom] x0 y0
    lassign [World $lon $lat $zoom] x y
    list [expr {$x - $x0}] [expr {$y - $y0}]
}

# The middle of the chart where the hand of the demo works
proc demo::Hand {} {
    list [expr {[winfo rootx .chart] - [winfo rootx .] + [winfo width .chart] / 2.0}] \
        [expr {[winfo rooty .chart] - [winfo rooty .] + [winfo height .chart] / 2.0}]
}

# ---- The steps

proc demo::do-start {lat lon zoom} {
    variable round
    if {$round} {
        # No jump: a hand brings the view back, when it is not there already.
        set more [expr {$zoom - [lindex [::lookout::chart view] 2]}]
        if {abs($more) > .15} { do-zoom $more [expr {.6 + abs($more)}] }
        lassign [Away $lat $lon] x y
        if {abs($x) > .4 * [winfo width .chart] || abs($y) > .3 * [winfo height .chart]} { do-move $lat $lon 1.5 }
        return
    }
    ::lookout::chart follow 0
    ::lookout::chart go $lon $lat -zoom $zoom -rotation 0
    set end [expr {[Now] + 5000}]
    while {[Now] < $end} {
        lassign [Away $lat $lon] x y
        if {hypot($x, $y) < 2 && abs([lindex [::lookout::chart view] 2] - $zoom) < .01} break
        Later 50
    }
    Whole
    Clear
    Cover 0
}

# Waits for the charts of the first `start`, before a boat sails and before a finger comes.
# The app can stand for a minute before its charts open. The world that it draws until then
# looks whole too, so only a chart that has something in the middle of the view counts.
proc demo::Ready {} {
    variable steps
    variable line
    variable patience
    variable ready
    variable found
    set at [lsearch -exact -index 2 $steps start]
    if {$at < 0} { set ready 1; return }
    lassign [lindex $steps $at] line - - lat lon zoom
    set from [Now]
    set told 0
    set same 0
    set was ""
    while 1 {
        if {[Now] - $from > $patience} { error "no chart came to $lat $lon in [expr {round($patience / 1000.0)}] seconds" }
        if {!$told && [Now] - $from > 8000} { set told 1; Cover 1 "The demo waits for its charts" }
        Later 100
        if {[::lookout::chart state] ne "open"} { set same 0; continue }
        # The app moves its first view for some seconds, and each new part of the charts can
        # do it again. So the view has to stay for two seconds.
        lassign [Away $lat $lon] x y
        set is [::lookout::chart view]
        if {hypot($x, $y) > 2 || abs([lindex $is 2] - $zoom) > .01} {
            if {$is eq $was} { ::lookout::chart follow 0; ::lookout::chart go $lon $lat -zoom $zoom -rotation 0 -ease 0 }
            set was $is
            set same 0
            continue
        }
        set was $is
        if {[chart::Waits] || [::lookout::chart building]} { set same 0; continue }
        if {$same % 5 == 0} { set found ""; ::lookout::pick at $lon $lat -command demo::Found }
        if {$found eq "0"} { set same 0; continue }
        if {[incr same] > 20 && $found eq "1"} break
    }
    set ready 1
    # `Run` takes an answer for a fault.
    return
}
proc demo::Found {status value args} { variable found [expr {$status eq "ok" && [llength $value] > 0}] }

# Only the chart is there: the first window of the app, a page, and a report close.
proc demo::Clear {} {
    if {[winfo exists .start]} { start::close }
    if {[winfo exists .page]} { page::close }
    if {[pick::shown]} { pick::close }
    Later 100
}

# Waits until the picture of the chart is whole, and at most 20 seconds.
proc demo::Whole {} {
    set end [expr {[Now] + 20000}]
    set quiet [Now]
    while {[Now] < $end && [Now] - $quiet < 1000} {
        if {[::lookout::chart state] ne "open" || [::lookout::chart building]} { set quiet [Now] }

        Later 50
    }
}

# One surface over all of the window, with TEXT on it. No one sees a chart that is
# not whole, and a cut in the time says so.
proc demo::Cover {on {text ""}} {
    set w .democover
    # At a start the beetle of the app covers the window. It flies off when the
    # first scene stands, and not when the first chart does.
    if {[winfo exists .splash]} {
        after cancel $::splash::look
        if {!$on} { splash::done; return }
        if {$text eq ""} { raise .splash; return }
        splash::End
    }
    if {$on} {
        if {![winfo exists $w]} {
            frame $w
            ztk::class $w add democover
            label $w.text
            place $w.text -relx .5 -rely .5 -anchor center
        }
        $w.text configure -text $text
        place $w -x 0 -y 0 -relwidth 1 -relheight 1
        raise $w
        if {[winfo exists .demomark]} { raise .demomark }
    } elseif {![winfo exists $w]} return
    foreach alpha [expr {$on ? "0 1 2 3" : "3 2 1 0"}] {
        ztk::class $w remove {*}[lsearch -all -inline [ztk::class $w] a?]
        ztk::class $w add a$alpha
        ztk::class $w.text [expr {$alpha == 3 ? "remove" : "add"}] away
        if {[info coroutine] ne ""} { Later 50 }
    }
    if {!$on} { destroy $w }
}

# Waits until the chart stands still: after a report closes, it goes back.
proc demo::Still {} {
    set end [expr {[Now] + 4000}]
    set was ""
    set since [Now]
    while {[Now] < $end && [Now] - $since < 250} {
        Later 30
        set now [::lookout::chart view]
        if {$now ne $was} { set was $now; set since [Now] }
    }
}

# The part of the screen at a point of the window
proc demo::Over {x y} {
    winfo containing [expr {[winfo rootx .] + round($x)}] [expr {[winfo rooty .] + round($y)}]
}

# The place comes to the middle of the chart, or to BESIDE the middle.
proc demo::do-move {lat lon seconds {beside {0 0}}} {
    lassign $beside bx by
    # The chart glides on after the lift, and loses its speed with this time.
    set after [expr {$::chart::glide / 1000}]
    lassign [Away $lat $lon] dx dy
    set dx [expr {$dx - $bx}]
    set dy [expr {$dy - $by}]
    # So short a drag is a hold, and that opens the menu.
    if {hypot($dx, $dy) < 12} return
    set n [expr {max(1, int(ceil(max(abs($dx) / (.9 * [winfo width .chart]), abs($dy) / (.75 * [winfo height .chart])))))}]
    set pause .5
    set each [expr {max(.5, double($seconds) / $n - $pause)}]
    # A finger that needs half a second for its first 10 points is a long press, and
    # that opens the menu. So a stroke is quicker than SECONDS when it must be: it
    # has gone 14 points after 0.3 seconds.
    set each [expr {max(.5, min($each, .3 * sqrt(.7 * hypot($dx, $dy) / $n / 7)))}]
    for {set i $n} {$i > 0} {incr i -1} {
        lassign [Away $lat $lon] dx dy
        set dx [expr {$dx - $bx}]
        set dy [expr {$dy - $by}]
        lassign [Hand] x y
        # The hand does this part of the way, and the glide does the rest.
        # A short move has no glide: the finger brings the place there and rests.
        set short [expr {hypot($dx, $dy) < 70}]
        set k [expr {$short ? 1 : 1 / (1 + $after / $each) / $i}]
        set dx [expr {$dx * $k}]
        set dy [expr {$dy * $k}]
        set x0 [expr {$x + $dx / 2}]
        set y0 [expr {$y + $dy / 2}]
        # On a small screen the scale or a button can lie there: higher up is chart.
        while {$y0 > 60 && [Over $x0 $y0] ne ".chart"} { set y0 [expr {$y0 - 12}] }
        # A finger goes a little beside the straight line.
        set bow [expr {hypot($dx, $dy) * .04}]
        set at { [expr {$x0 - $dx * $t + $side * $dy}] [expr {$y0 - $dy * $t - $side * $dx}] }
        set side 0
        set t 0
        if {[Is mouse]} { Bring $x0 $y0; Mouse press $x0 $y0 } else { Touch down 90 $x0 $y0 }
        Glide [expr {$each * 1000}] [expr {$short ? "stop" : "throw"}] {
            set side [expr {.04 * sin($t * acos(-1))}]
            if {[Is mouse]} { Mouse drag {*}[subst $at] } else { Touch move 90 {*}[subst $at] }
        }
        if {[Is mouse]} { Mouse release {*}[subst $at] } else { Touch up 90 {*}[subst $at] }
        Wait [expr {$pause * 1000 + 400}]
    }
}

proc demo::do-zoom {levels seconds} {
    if {[Is mouse]} {
        # As two fingers on a touchpad: many small steps of the wheel. The app
        # zooms one level for 480.
        Bring {*}[Hand]
        set done 0
        Glide [expr {$seconds * 1000}] stop {
            set new [expr {round($levels * 480 * $t) - $done}]
            if {$new} { Wheel $new; incr done $new }
        }
        return
    }
    set n [expr {max(1, int(ceil(abs($levels) / 1.7)))}]
    set ms [expr {max(300, ($seconds * 1000 - ($n - 1) * 400) / $n)}]
    set wide [expr {min(420, .8 * min([winfo width .chart], [winfo height .chart]))}]
    set near [expr {$wide / 2.0 ** (abs($levels) / $n)}]
    lassign [expr {$levels > 0 ? [list $near $wide] : [list $wide $near]}] a b
    for {set i 0} {$i < $n} {incr i} {
        lassign [Hand] x y
        # The two fingers stand as those of a right hand do.
        set at { [expr {$x + $side * $r * .5 * .8}] [expr {$y - $side * $r * .5 * .6}] }
        foreach {id side} {90 -1 91 1} { set r $a; Touch down $id {*}[subst $at] }
        Glide $ms stop {
            set r [expr {$a * ($b / $a) ** $t}]
            foreach {id side} {90 -1 91 1} { Touch move $id {*}[subst $at] }
        }
        Wait 80
        foreach {id side} {90 -1 91 1} { Touch up $id {*}[subst $at] }
        if {$i < $n - 1} { Wait 400 }
    }
}

proc demo::Wheel {delta} {
    variable own 1
    variable pointer
    try { ztk::inject . wheel {*}[lmap v $pointer { expr {round($v)} }] $delta } finally { set own 0 }
}

# The control with the name NAME that a person can press now, or ""
proc demo::Control {name} {
    foreach row [ztk::tree .] {
        set w [lindex $row 0]
        if {[winfo toplevel $w] ne "." || $w eq "." || ![winfo viewable $w]} continue
        set is [dict get [ztk::accessible $w] -name]
        if {$is eq "" && [catch { $w cget -text } is]} continue
        if {![string match $name $is]} continue
        lassign [Middle $w] x y
        set at [winfo containing [expr {[winfo rootx .] + round($x)}] [expr {[winfo rooty .] + round($y)}]]
        if {$at eq $w || [string match $w.* $at]} { return $w }
    }
}

proc demo::Middle {w} {
    list [expr {[winfo rootx $w] - [winfo rootx .] + [winfo width $w] / 2}] [expr {[winfo rooty $w] - [winfo rooty .] + [winfo height $w] / 2}]
}

proc demo::Press {x y} {
    if {[Is mouse]} {
        Bring $x $y
        Mouse press $x $y
        Wait 90
        Mouse release $x $y
    } else {
        Touch down 90 $x $y
        Wait 180
        Touch up 90 $x $y
    }
    Wait 400
}

proc demo::do-tap {args} {
    if {[llength $args] == 2} {
        lassign $args lat lon
        # A finger brings the thing under the cross, and presses the card there.
        if {[Is finger]} { Aim $lat $lon; return }
        lassign [Away $lat $lon] dx dy
        lassign [Hand] x y
        set x [expr {$x + $dx}]
        set y [expr {$y + $dy}]
        if {$x < 0 || $y < 0 || $x > [winfo width .] || $y > [winfo height .]} { error "the place $lat $lon is not on the screen" }
        Menu $x $y
        return
    }
    set name [lindex $args 0]
    # The colors stand in the settings, when no button of the bar has them.
    if {$name in {Day Dusk Night} && [Control $name] eq "" && [Control Settings] ne ""} {
        Press {*}[Middle [Control Settings]]
        Wait 600
        # On a phone the list of the pages comes first.
        if {[Control $name] eq ""} { Press {*}[Middle [Seen "Display*"]]; Wait 600 }
        Press {*}[Middle [Seen $name]]
        Wait 800
        Press {*}[Middle [Seen "Close*"]]
        return
    }
    Press {*}[Middle [Seen $name]]
}

# Waits until the menu M is there.
proc demo::Open {m why} {
    set end [expr {[Now] + 4000}]
    while {![winfo exists $m] || ![winfo viewable $m] || [winfo width $m] < 9} {
        if {[Now] > $end} { error $why }
        Later 50
    }
}

proc demo::Aim {lat lon} {
    # A place that is off the screen, or under the scale or a button, comes nearer first.
    lassign [Away $lat $lon] dx dy
    lassign [Hand] x y
    if {abs($dx) > .4 * [winfo width .chart] || abs($dy) > .27 * [winfo height .chart] || [Over [expr {$x + $dx}] [expr {$y + $dy}]] ne ".chart"} { do-move $lat $lon 1.4 }
    for {set i 0} {$i < 4} {incr i} {
        Still
        lassign [Away $lat $lon] dx dy
        # On the cross itself a tap opens the report, and that is what comes next. The
        # cross stands above the middle, as the bar is over the chart. A place that is
        # only near it can have another name in the line: a short drag brings it there.
        lassign [hud::Middle] cx cy
        set px [expr {[winfo width .chart] / 2.0 + $dx}]
        set py [expr {[winfo height .chart] / 2.0 + $dy}]
        if {[aim::on $px $py] && $::hud::shown} {
            if {hypot($px - $cx, $py - $cy) < 12} break
            do-move $lat $lon .5 [list [expr {$cx - [winfo width .chart] / 2.0}] [expr {$cy - [winfo height .chart] / 2.0}]]
            continue
        }
        # A tap brings the place under the cross. The finger counts from the window,
        # and the chart can begin below a title bar.
        lassign [Hand] x y
        Press [expr {$x + $dx}] [expr {$y + $dy}]
    }
    if {$i == 4} { error "the place $lat $lon did not come under the cross" }
    # A person reads the line at the top, and wants more.
    Press {*}[Middle [Seen "Open the report: *"]]
}

# With a mouse: the right button, and the first line of the menu.
proc demo::Menu {x y} {
    Bring $x $y
    if {[tk windowingsystem] eq "aqua"} {
        # The menu is one of the system there, and no part of this window. So the
        # report opens as its line "What is here?" does it.
        Wait 400
        pick::ask [expr {$x - [winfo rootx .chart] + [winfo rootx .]}] [expr {$y - [winfo rooty .chart] + [winfo rooty .]}]
        return
    }
    Mouse press $x $y 3
    Wait 90
    Mouse release $x $y 3
    set m .chart.menu
    Open $m "no menu of the chart at $x $y"
    Wait 500
    lassign [Middle $m] mx
    Press $mx [expr {[winfo rooty $m] - [winfo rooty .] + [$m yposition 0] + 12}]
}

# The control with this name, when a person sees it. A new page can need a moment.
proc demo::Seen {name} {
    set end [expr {[Now] + 4000}]
    while {[set w [Control $name]] eq ""} {
        if {[Now] > $end} { error "a person sees no \"$name\" now" }
        Later 50
    }
    # A person reads it first.
    if {[string match "*: \*" $name]} { Wait 1300 } elseif {[string match "OK, *" $name]} { Wait 2500 }
    return $w
}

proc demo::do-try {name} {
    set w [Control $name]
    if {$w ne ""} { Press {*}[Middle $w] }
}

# The finger goes POINTS down from the control NAME, or up with a minus.
proc demo::do-swipe {name points} {
    if {[Is mouse] || abs($points) < 12} return
    lassign [Middle [Seen $name]] x y
    Touch down 90 $x $y
    # The app gets the press only with the first real move, so the circle is away
    # until then: it would take the press.
    place forget .demofinger90
    update idletasks
    Touch move 90 $x [expr {$y + ($points < 0 ? -12 : 12)}]
    Glide 260 stop { Touch move 90 $x [expr {$y + $points * max($t, 12.0 / abs($points))}] }
    Touch up 90 $x [expr {$y + $points}]
    Wait 400
}

proc demo::do-wait {seconds} {
    variable still 1
    Wait [expr {$seconds * 1000}]
    set still 0
}

# While the screen is at rest (app/rest.tcl) only the boat sails. 1 when it was.
proc demo::Rested {} {
    if {[info commands ::rest::state] eq "" || [rest::state] ne "rest"} { return 0 }
    while {[rest::state] eq "rest"} { do-wait .5 }
    return 1
}

# ---- The boat, as NMEA 0183 on this device, where the app looks by itself

# The way as {LAT LON METERS COURSE ...}. A boat turns in a bow and not on the spot,
# so each corner is cut four times. The new points stay inside the old line.
proc demo::Bend {points} {
    for {set i 0} {$i < 4} {incr i} {
        set out [lrange $points 0 1]
        foreach {lat lon} [lrange $points 0 end-2] {lat1 lon1} [lrange $points 2 end] {
            foreach k {.25 .75} { lappend out [expr {$lat + ($lat1 - $lat) * $k}] [expr {$lon + ($lon1 - $lon) * $k}] }
        }
        set points [list {*}$out {*}[lrange $points end-1 end]]
    }
    set out {}
    set gone 0
    foreach {lat lon} [lrange $points 0 end-2] {lat1 lon1} [lrange $points 2 end] {
        set north [expr {($lat1 - $lat) * 111120}]
        set east [expr {($lon1 - $lon) * 111320 * cos($lat * acos(-1) / 180)}]
        set course [expr {fmod(atan2($east, $north) * 180 / acos(-1) + 360, 360)}]
        lappend out $lat $lon $gone $course
        set gone [expr {$gone + hypot($north, $east)}]
    }
    list {*}$out $lat1 $lon1 $gone $course
}

# LAT LON COURSE of the way after METERS
proc demo::Along {way meters} {
    foreach {lat lon from course} [lrange $way 0 end-4] {lat1 lon1 to -} [lrange $way 4 end] {
        if {$meters <= $to} {
            set k [expr {$to > $from ? max(0, ($meters - $from) / ($to - $from)) : 0}]
            return [list [expr {$lat + ($lat1 - $lat) * $k}] [expr {$lon + ($lon1 - $lon) * $k}] $course]
        }
    }
    list $lat1 $lon1 $course
}

proc demo::do-way {args} {
    variable points $args
    variable way [Bend $args]
    variable depths {}
}

# One depth for each point of the way, as the chart prints them. The boat turns inside a
# corner, so a depth counts where the boat is nearest to its point, and changes evenly from
# there to the next one.
proc demo::do-depths {args} {
    variable points
    variable way
    variable depths {}
    set after 0
    foreach {lat lon} $points depth $args {
        set best ""
        foreach {a b meters -} $way {
            if {$meters < $after} continue
            set far [expr {hypot($a - $lat, ($b - $lon) * cos($lat * acos(-1) / 180))}]
            if {$best eq "" || $far < $best} { set best $far; set at $meters }
        }
        lappend depths $at $depth
        set after $at
    }
}

# The depth of the file after METERS of the way
proc demo::Deep {depths meters} {
    foreach {from low} [lrange $depths 0 end-2] {to high} [lrange $depths 2 end] {
        if {$meters <= $to} { return [expr {$to > $from ? $low + ($high - $low) * max(0, $meters - $from) / double($to - $from) : $high}] }
    }
    return $high
}

proc demo::do-boat {meters knots} {
    variable server
    variable sail
    variable way
    variable gone
    if {$way eq ""} { error "the boat has no way yet" }
    # In a new round it sails on. Near the end of its way it begins anew, and only
    # when nobody sees it: a boat never jumps.
    if {$server ne "" && ([lindex $way end-1] - $gone > 400 || [Seeing])} return
    set gone $meters
    variable since [Now]
    variable speed [list $knots $knots [Now] 1]
    variable depth ""
    after cancel $sail
    # Another program that sails a boat on this port keeps it.
    if {$server eq "" && [catch { socket -server demo::Came -myaddr 127.0.0.1 10110 } server]} {
        puts stderr "demo: no boat of its own: $server"
        set server ""
    }
    if {$server ne ""} Sail
}

# A made-up ship comes from METERS away, DEGREES to the right of the bow, and after SECONDS it
# is 100 meters behind the place that the boat then has. So the app warns of it.
proc demo::do-ship {meters degrees seconds {name "MADE UP"}} {
    variable server
    variable way
    variable gone
    variable ship
    variable told {0 0}
    if {$server eq ""} { error "a ship needs a boat first" }
    lassign [Along $way $gone] lat lon course
    lassign [From $lat $lon [expr {$course + $degrees}] $meters] a b
    lassign [Along $way [expr {$gone + [Knots] * 1852 / 3600 * $seconds - 100}]] c d
    lassign [Between $a $b $c $d] to far
    # Another round has another ship: none jumps.
    set number [expr {$ship eq "" ? 899000001 : [dict get $ship number] + 1}]
    set ship [dict create number $number name [string toupper $name] lat $a lon $b course $to speed [expr {$far / $seconds}] since [Now]]
}

# The place METERS from LAT LON toward COURSE
proc demo::From {lat lon course meters} {
    set r [expr {$course * acos(-1) / 180}]
    list [expr {$lat + $meters * cos($r) / 111320.0}] [expr {$lon + $meters * sin($r) / 111320.0 / cos($lat * acos(-1) / 180)}]
}

# The course and the meters from A B to C D
proc demo::Between {a b c d} {
    set north [expr {($c - $a) * 111320.0}]
    set east [expr {($d - $b) * 111320.0 * cos($a * acos(-1) / 180)}]
    list [expr {fmod(atan2($east, $north) * 180 / acos(-1) + 360, 360)}] [expr {hypot($north, $east)}]
}

# What the ship says now: its place each second, and its name every five
proc demo::Ship {} {
    variable ship
    variable told
    if {$ship eq ""} return
    set now [Now]
    lassign $told placed named
    set out ""
    dict with ship {
        if {$now - $placed >= 1000} {
            set placed $now
            lassign [From $lat $lon $course [expr {$speed * ($now - $since) / 1000.0}]] y x
            append out [Radio [list 1 6 0 2 $number 30 0 4 128 8 [expr {round($speed * 36000 / 1852)}] 10 1 1 \
                [expr {round($x * 600000)}] 28 [expr {round($y * 600000)}] 27 [expr {round($course * 10) % 3600}] 12 \
                [expr {round($course) % 360}] 9 [expr {$now / 1000 % 60}] 6 0 2 0 3 0 1 0 19]]
        }
        if {$now - $named >= 5000} {
            set named $now
            set letters {}
            foreach c [split [format %-20.20s $name] ""] { lappend letters [expr {[scan $c %c] & 63}] 6 }
            append out [Radio [list 24 6 0 2 $number 30 0 2 {*}$letters 0 8]]
        }
    }
    set told [list $placed $named]
    return $out
}

# The sentence of the radio of a ship, from NUMBER BITS ...
proc demo::Radio {fields} {
    set bits ""
    foreach {v n} $fields { append bits [format %0${n}b [expr {$v & ((1 << $n) - 1)}]] }
    set text ""
    for {set i 0} {$i < [string length $bits]} {incr i 6} {
        set c [scan [string range $bits $i $i+5] %b]
        append text [format %c [expr {$c < 40 ? $c + 48 : $c + 56}]]
    }
    return "!AIVDM,1,1,,A,$text,0*[Sum AIVDM,1,1,,A,$text,0]\r\n"
}

# The two digits at the end of a sentence
proc demo::Sum {body} {
    set sum 0
    foreach c [split $body ""] { set sum [expr {$sum ^ [scan $c %c]}] }
    format %02X $sum
}

# 1 when the boat is on the screen
proc demo::Seeing {} {
    variable way
    variable gone
    lassign [Along $way $gone] lat lon
    lassign [Away $lat $lon] x y
    expr {abs($x) < .55 * [winfo width .chart] && abs($y) < .55 * [winfo height .chart]}
}

# A press on "Back to boat". A program with no plugins knows no boat, and there a
# hand goes back.
proc demo::do-back {seconds} {
    variable way
    variable gone
    set w [Control "Back to boat"]
    if {$w ne ""} { Press {*}[Middle $w]; Wait [expr {$seconds * 1000}]; Still; return }
    lassign [Along $way $gone] lat lon
    do-move $lat $lon $seconds
}

proc demo::do-speed {knots seconds} {
    variable speed
    set speed [list [Knots] $knots [Now] [expr {max(1, $seconds * 1000)}]]
}

proc demo::Came {c host port} {
    variable clients
    fconfigure $c -blocking 0 -buffering none -translation lf
    fileevent $c readable [list demo::Gone $c]
    lappend clients $c
}

proc demo::Gone {c {all 0}} {
    variable clients
    if {!$all && ![catch { read $c }] && ![eof $c]} return
    catch { close $c }
    set clients [lsearch -all -inline -exact -not $clients $c]
}

proc demo::Sail {} {
    variable clients
    variable sail [after 200 demo::Sail]
    variable gone
    variable since
    variable way
    variable depth
    variable depths
    set now [Now]
    set knots [Knots]
    set gone [expr {$gone + $knots * 1852 / 3600000 * ($now - $since)}]
    set since $now
    lassign [Along $way $gone] lat lon course
    # From far away the chart answers with a shoal beside the boat, so the depth of
    # before stays then.
    if {$depths ne ""} { set depth [Deep $depths $gone] } elseif {[lindex [::lookout::chart view] 2] >= 14.4} { ::lookout::pick at $lon $lat -command demo::Water }
    # The numbers of a real sensor are never quite still.
    set text [Sentences $lat $lon $course [expr {max(0, $knots + ($knots > .2 ? .1 * sin($now / 900.0) : 0))}] $depth][Ship]
    foreach c $clients { if {[catch { puts -nonewline $c $text }]} { Gone $c 1 } }
}

proc demo::Knots {} {
    variable speed
    lassign $speed was new from ms
    expr {$was + ($new - $was) * min(1.0, ([Now] - $from) / double($ms))}
}

# The depth that the chart has at the boat, and none where it has none.
proc demo::Water {status value args} {
    variable depth
    if {$status ne "ok"} return
    lassign [Depth $value] low high
    if {$low eq ""} { set depth ""; return }
    set new [expr {$low + ($high - $low) * .4}]
    set depth [expr {$depth eq "" ? $new : $depth + ($new - $depth) * .04}]
}

# The least and the most water of a depth area among these objects, in meters
proc demo::Depth {things} {
    set out {}
    foreach thing $things {
        if {[dict get $thing class] ni {DEPARE DRGARE}} continue
        set of {DRVAL1 "" DRVAL2 ""}
        foreach row [dict get $thing source] { dict set of [dict get $row label] [dict get $row value] }
        set low [dict get $of DRVAL1]
        if {$low eq ""} continue
        set high [dict get $of DRVAL2]
        # The shallower one counts where two meet.
        if {$out eq "" || $low < [lindex $out 0]} { set out [list $low [expr {$high eq "" ? $low : $high}]] }
    }
    return $out
}

proc demo::Sentences {lat lon course knots depth} {
    set now [clock seconds]
    set out ""
    foreach body [list \
        "GPRMC,[clock format $now -format %H%M%S.00 -gmt 1],A,[Degrees $lat 2 N S],[Degrees $lon 3 E W],[format %.1f,%.1f $knots $course],[clock format $now -format %d%m%y -gmt 1],,,A" \
        [format HCHDT,%.1f,T $course] {*}[expr {$depth eq "" ? "" : [list [format SDDPT,%.1f,0.0 $depth]]}]] {
        append out "$$body*[Sum $body]\r\n"
    }
    return $out
}

proc demo::Degrees {v wide plus minus} {
    # In whole parts of a minute first, so 59.99999 does not become 60.0000.
    set n [expr {round(abs($v) * 600000)}]
    format "%0*d%07.4f,%s" $wide [expr {$n / 600000}] [expr {($n % 600000) / 10000.0}] [expr {$v < 0 ? $minus : $plus}]
}

# ---- The whole

proc demo::play {} {
    variable playing 1
    variable steps
    variable again
    variable down
    variable round 0
    variable ready 0
    variable mine [::lookout::mariner get]
    while 1 {
        set fault ""
        set rested 0
        variable line
        if {!$ready && [catch Ready fault]} {
            puts stderr "demo, line $line: $fault"
        } else { foreach step $steps {
            # What was open before the rest is closed, so it begins again.
            if {[set rested [Rested]]} break
            set args [lassign $step line only word]
            if {$only ne "" && ![Is $only]} continue
            if {[catch { do-$word {*}$args } fault]} {
                puts stderr "demo, line $line: $fault"
                break
            }
            set fault ""
        } }
        # A demo that stands still tells nobody why.
        if {$fault ne ""} {
            foreach id [dict keys $down] { Touch up $id {*}[dict get $down $id] }
            Cover 1 [expr {$again ? "The demo stopped, and begins again" : "The demo stopped"}]
            Wait 4000
        }
        if {!$again && !$rested} break
        Back
        if {$fault ne ""} { Cover 0 }
        incr round
    }
    after 0 demo::Stop
}

# The settings of the person come back.
proc demo::Back {} {
    variable mine
    if {$mine eq ""} return
    set now [::lookout::mariner get]
    set change {}
    dict for {name value} $mine { if {$name ne "scheme" && [dict get $now $name] ne $value} { lappend change $name $value } }
    if {$change ne ""} { ::lookout::mariner set {*}$change }
    if {[dict get $now scheme] ne [dict get $mine scheme]} { screen::scheme [dict get $mine scheme] }
}

proc demo::Stop {} {
    variable playing
    variable own
    variable down
    variable next
    variable clients
    variable server
    variable sail
    variable ship
    variable pointer
    if {!$playing} return
    set playing 0
    after cancel $next
    after cancel $sail
    catch { rename demo::Player "" }
    # The fingers of the demo go, and the real one stays.
    set own 1
    dict for {id at} $down {
        destroy .demofinger$id
        catch { ztk::inject . touch cancel $id {*}[lmap v $at { expr {round($v)} }] }
    }
    set own 0
    set down {}
    if {[winfo exists .demopointer]} {
        set own 1
        catch { ztk::inject . release 1 {*}[lmap v $pointer { expr {round($v)} }] }
        set own 0
    }
    destroy .demofinger90 .demofinger91 .demopointer .democover
    if {$ship eq ""} { destroy .demomark } else { Leave [expr {[Now] + 5000}] }
    Back
    foreach c $clients { Gone $c 1 }
    if {$server ne ""} { close $server; set server "" }
    puts "demo: the end"
}

# The app keeps a ship for three minutes after its last report, as it must for a real one.
# So "Demo" stays until no list has the ship. Before END a list that just opened can be empty.
proc demo::Leave {end {status ok} {rows {}}} {
    if {[Now] > $end && ($status ne "ok" || ![llength [lsearch -all -inline -glob [lmap row $rows { dict get $row id }] t899000*]])} {
        destroy .demomark
        # The list stays open for the part "Ships" of the bar.
        if {![ships::needs]} { ::lookout::table open org.beetlebug.ais targets 0 }
        return
    }
    Sign
    ::lookout::table open org.beetlebug.ais targets 1
    after 500 [list ::lookout::table rows org.beetlebug.ais targets -command [list demo::Left $end]]
}
# `Run` takes an answer for a fault.
proc demo::Left {end status value args} { after 0 [list demo::Leave $end $status $value]; return }

# A press with button 3 while a finger is down is the long press that ztk makes of
# the finger of the demo.
proc demo::Real {{button ""}} {
    variable own
    variable down
    if {!$own && ($button ne "3" || ![dict size $down])} Stop
}

# ---- The start

set app [file join [file dirname [info nameofexecutable]] app main.tcl]
if {![file exists $app]} { set app [file join [file dirname [file dirname [file normalize [info script]]]] app main.tcl] }
set ::demo::again [expr {"-again" in $argv}]
foreach f {finger mouse} { if {"-$f" in $argv} { set ::demo::form $f; set argv [lsearch -all -inline -exact -not $argv -$f] } }
# The size of the window, for a film on a screen where no window manager gives it one
set size ""
if {[set i [lsearch -exact $argv -size]] >= 0} { set size [lindex $argv $i+1]; set argv [lreplace $argv $i $i+1] }
set argv [lassign [lsearch -all -inline -exact -not $argv -again] file]
if {$file eq "" || ($size ne "" && ![regexp {^\d+x\d+$} $size])} { puts stderr "lookout play.tcl DEMO ?-again? ?-finger|-mouse? ?-size WIDTHxHEIGHT? ?CHART ...?"; exit 2 }
if {[catch { demo::Read $file } ::demo::steps]} { puts stderr $::demo::steps; exit 2 }
uplevel #0 [list source $app]
if {$size ne ""} { lassign [split $size x] w h; wm minsize . $w $h; wm geometry . $size }
ztk::style add {
    Frame.demofinger { background: rgba(255, 255, 255, 0.75); border: 1px solid rgba(16, 32, 44, 0.35); border-radius: 15px; }
    Label.demopointer { background: transparent; color: #101820; padding: 0px; }
    Label.demopointer:hover { background: transparent; }
    Frame.democover.a0 { background: rgba(16, 32, 44, 0.15); }
    Frame.democover.a1 { background: rgba(16, 32, 44, 0.45); }
    Frame.democover.a2 { background: rgba(16, 32, 44, 0.75); }
    Frame.democover.a3 { background: rgb(16, 32, 44); }
    Frame.democover Label { background: transparent; color: white; font-size: 24px; font-weight: 600; }
    Frame.democover Label.away { color: transparent; }
    Label.demomark { background: rgba(40, 50, 60, 0.70); color: white; font-size: 13px; font-weight: 600; border-radius: 9px; padding: 2px 10px; }
    :root.night Label.demomark { color: var(--soft); }
}
foreach e {<<TouchBegan>> <Key> <MouseWheel>} { bind all $e +demo::Real }
bind all <Button> {+demo::Real %b}
demo::Cover 1
label .demomark -text "Demo"
ztk::class .demomark add demomark
demo::Sign
raise [expr {[winfo exists .splash] ? ".splash" : ".demomark"}]
after 0 { coroutine demo::Player demo::play }
