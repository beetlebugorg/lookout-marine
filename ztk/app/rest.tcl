# The screen at rest: after some minutes with no touch, only the chart, its scale,
# and the numbers of the boat stay on a screen that is always on.
#
#   rest::watch MS       rests after MS with no touch, and never for 0
#   rest::wake           brings all back
#   rest::state          "chart", or "rest"
#
# White and black are the two ends of what a panel can do, and still parts of such
# a color leave a shadow on some of them. So the card has the color of the water at
# rest (`calm` in app/theme.css), and it goes to and fro at the foot of the chart,
# too slowly to disturb: a digit leaves its place in some seconds.
#
# It rests only in a window that fills the screen, and only while the picture says
# all that it must: the boat is on it, no alarm waits, and no work is under way. An
# alarm, a lost position, and a lost source of boat data bring all back at once.
# What the app says in the line at the top, such as "Old charts may be missing a danger",
# stands on the card then: a person who comes to the wheel at night must still
# read it.
#
# A demo (demo/play.tcl) comes to rest by the clock alone: nobody sails there. The
# chart then follows its boat, and the demo keeps its finger still.
#
# The touch that ends the rest is no tap. For a second after an alarm no touch does
# anything: the finger was on its way before the alarm came.

namespace eval rest {
    variable after 0
    # An open page or report waits longer, as a person can read in it.
    variable pages 600000
    variable every 5000
    # The card stays so many points away from the boat.
    variable apart 90
    variable on 0
    # The clock at the last touch, and the steps of the card
    variable last 0
    variable steps 0
    variable timer ""
    variable sources {}
    variable known ""
    # The boat on the screen, and how often it had no point there
    variable where ""
    variable missing 0
}

proc rest::Now {} { clock milliseconds }
proc rest::Full {} { wm attributes . -fullscreen }
proc rest::state {} { variable on; expr {$on ? "rest" : "chart"} }

proc rest::watch {ms} {
    variable after $ms
    variable timer
    variable every
    variable last [Now]
    after cancel $timer
    wake
    if {!$ms} return
    if {[info commands ::screen::PlaceBusy] eq ""} {
        rename ::screen::Place ::screen::PlaceBusy
        proc ::screen::Place {} { ::screen::PlaceBusy; ::rest::Place }
        foreach event {<Button> <Key> <Motion> <<TouchBegan>> <<TouchMoved>> <<PinchMoved>>} { bind all $event +rest::Touch }
        # The wheel only over the chart: a binding for all takes it from every page, which then does not scroll.
        foreach event {<MouseWheel> <TouchpadScroll>} { bind LookoutChart $event +rest::Touch }
        # This one comes before a tap: see `caught` in app/chart/gestures.tcl.
        bind all <<ChartTouch>> { if {$::rest::on} { set ::chart::caught 1 }; rest::Touch }
    }
    app::on .chart <<LookoutBoat>> rest::Boat
    set timer [after $every rest::Step]
}

# "" with no demo, else 1 while its finger is still
proc rest::Demo {} { if {[info exists ::demo::playing] && $::demo::playing} { return $::demo::still } }

proc rest::Touch {} {
    # The finger of the demo (demo/play.tcl) is no person.
    if {[info exists ::demo::own] && $::demo::own} return
    variable last [Now]
    wake
}

# A class of the window gives its colors to all parts since ztk 1.0.0-beta.29. Before
# it only a new scheme does, so with that version the last line can go.
proc rest::Colors {how} {
    ztk::class . $how calm
    foreach scheme [expr {$::screen::night ? {light dark} : {dark light}}] { ztk::style scheme $scheme }
}

# HOLD milliseconds after it no touch does anything.
proc rest::wake {{hold 0}} {
    variable on
    if {!$on} return
    set on 0
    Colors remove
    set ::screen::form ""
    place forget .rest
    destroy .bar.numbers.says
    if {$hold} { place .rest -in . -x 0 -y 0 -relwidth 1 -relheight 1; after $hold rest::Free } else { destroy .rest }
    screen::layout
}
proc rest::Free {} { variable on; if {!$on} { destroy .rest } }

# The picture has no place for the card, or no boat. It tries again after a while.
proc rest::Off {} { variable last [Now]; wake }

# Something that a person must see: all comes back, and the time runs again.
proc rest::Call {} { variable last [Now]; wake 1000 }

proc rest::Step {} {
    variable timer
    variable every
    variable steps
    variable on
    after cancel $timer
    set timer [after $every rest::Step]
    if {![winfo exists .chart]} return
    if {![Full] || [Asks]} { variable last [Now]; wake; return }
    if {$on} {
        Sources
        incr steps
        Pin
        Place
    } elseif {[Quiet] && ![motion::busy] && [Whole]} Rest
}

# A person has to answer first: the first start, a guide, an alarm, or a menu.
proc rest::Asks {} {
    expr {[winfo exists .alert] || [winfo exists .start] || [winfo exists .splash] || $::page::guide ne "" || [grab current] ne ""}
}

proc rest::Quiet {} {
    variable after
    variable pages
    variable last
    set quiet [expr {[Now] - $last}]
    if {[Demo] ne ""} { return [expr {$quiet >= $after && [Demo]}] }
    expr {$quiet >= $after && ($quiet >= $pages || !([page::shown] || [pick::shown] || [motion::here .goto]))}
}

# The picture says all that a person needs: no chart is being made or drawn, and
# the boat is on it.
proc rest::Whole {} {
    if {$::hud::busywith ne "" || [lindex [::lookout::chart state] 0] ne "open"} { return 0 }
    if {[dict get [::lookout::boat position] state] ne "live" || [Demo] ne ""} { return 1 }
    expr {[Pin] ne ""}
}

# Asks where the boat is on the screen, and sets `where` to {X Y}, or to nothing
# when the boat is not on it. A new pin has its point after the next picture, so a
# point that is missing once is still the one of before.
proc rest::Pin {} {
    variable where
    variable missing
    set fix [::lookout::boat position]
    if {[dict get $fix state] ne "live"} {
        ::lookout::chart unpin rest
        set where ""
        return
    }
    set pins [::lookout::chart pins]
    ::lookout::chart pin rest [dict get $fix lon] [dict get $fix lat]
    if {![dict exists $pins rest]} {
        if {[incr missing] > 1} { set where "" }
        return $where
    }
    set missing 0
    lassign [dict get $pins rest] x y
    set in [expr {$x >= 0 && $y >= 0 && $x <= [winfo width .chart] && $y <= [winfo height .chart]}]
    set where [expr {$in ? [list $x $y] : ""}]
}

proc rest::Rest {} {
    variable on 1
    variable steps 0
    variable sources ""
    # What stands in a field and has no clear end is no choice: a "1" can be the
    # beginning of 12 meters.
    if {[page::shown]} { depths::Drop; focus .chart; page::close }
    if {[pick::shown]} pick::close
    goto::close
    if {[change::on]} change::done
    destroy .rest
    Colors add
    # It lies on the card and has the first touch there.
    frame .rest
    ztk::class .rest add clear
    if {[Demo] ne ""} { ::lookout::chart follow 1 }
    ztk::accessible .rest -name "Show the buttons" -role button
    Sources
    screen::layout
}

# A position that is lost, or an alarm
proc rest::Boat {} {
    variable on
    variable known
    set now [dict get [::lookout::boat position] state]
    if {$on && $now eq "lost" && $known ne "lost"} Call
    set known $now
}

# With no source, a chart with no ships looks like water with no ships. A source
# that is connected and sends nothing says "no data".
proc rest::Sources {} {
    variable sources
    set now {}
    foreach p [guest::Listed] { foreach i [dict get $p items] { if {[dict get $i state] eq "connected" && [dict get $i detail] ne "no data"} { lappend now [dict get $i id] } } }
    foreach id $sources {
        if {$id in $now} continue
        Call
        screen::note "A source of your boat data is lost.\nShips near you may be missing on the chart." 1
        return
    }
    set sources $now
}

# To and fro between 0 and MOST
proc rest::Way {step most} {
    if {$most < 1} { return 0 }
    set at [expr {$step % (2 * $most)}]
    expr {$at > $most ? 2 * $most - $at : $at}
}

# {STEP X Y} for the next step at which a card of WIDE and HIGH is away from the
# boat: at the foot of the window, or at its top when the foot has no such place.
proc rest::Clear {step boat wide high x0 y0 x1 y1} {
    variable apart
    set most [expr {$x1 - $x0 - $wide}]
    foreach foot [list $y1 [expr {$y0 + $high + 24}]] {
        for {set n $step} {$n <= $step + max(2, $most)} {incr n} {
            set x [expr {$x0 + [Way [expr {2 * $n}] $most]}]
            set y [expr {$foot - [Way $n 24]}]
            if {$boat ne ""} {
                lassign $boat bx by
                if {$bx > $x - $apart && $bx < $x + $wide + $apart && $by > $y - $high - $apart && $by < $y + $apart} continue
            }
            return [list $n $x $y]
        }
    }
}

# After the screen has placed all parts: what goes, goes, and the card moves.
proc rest::Place {} {
    variable on
    variable steps
    if {!$on} { if {[winfo exists .rest]} { raise .rest }; return }
    if {[winfo exists .alert]} { Call; return }
    set n .bar.numbers
    foreach w {.what .picture} { if {[screen::Placed $w]} { place forget $w } }
    hud::away
    foreach w {.bar.turn .bar.goto} { if {[winfo manager $w] ne ""} { [winfo manager $w] forget $w } }
    foreach w {.follow .compass} { if {[winfo manager $w] in {grid pack}} { [winfo manager $w] forget $w } }
    foreach side {left mid right} { pack forget .bar.strip.$side }
    # The rules of the buttons that went, also with no cell beside them
    foreach w [grid slaves $n] { if {[regexp {\.rule(end|[lr](goto|boat|north|zoom))$} $w]} { grid forget $w } }
    if {[winfo manager $n.zoom] ne ""} {
        # An empty column keeps its least width, and it is in no `all`. In one line its rule goes too.
        set column [dict get [grid info $n.zoom] -column]
        grid forget $n.zoom
        if {[lindex [grid size $n] 1] == 1} {
            grid columnconfigure $n $column -weight 0 -uniform "" -minsize 0
            foreach w [grid slaves $n -column [expr {$column - 1}]] { if {[string match $n.rule* $w]} { grid forget $w } }
        }
    }
    lassign [screen::Room [winfo width .chart] [winfo height .chart]] x0 y0 x1 y1
    # The bar keeps its form and all of its numbers, and it is only as wide as they
    # need, so it has room to go to and fro. On a phone it goes up and down.
    if {$::screen::tail} { grid columnconfigure $n $::screen::tail -minsize 0 }
    if {"zoom" in $::hud::cells} { grid columnconfigure $n all -minsize 0 }
    update idletasks
    # The update can have ended the rest.
    if {!$on} return
    set wide [expr {min($x1 - $x0, $x1 - $x0 >= $::screen::single - 12 ? max([winfo reqwidth $n] + 14, 30 + [font measure [letters 13 bold] [.bar.words cget -text]]) : $x1 - $x0)}]
    set bar [screen::High]
    set high $bar
    set above {}
    foreach w {.scale .credit} { if {[screen::Placed $w]} { lappend above $w; incr high [expr {[winfo reqheight $w] + 6}] } }
    set boat ""
    if {[dict get [::lookout::boat position] state] eq "live"} {
        variable where
        set boat $where
        if {$boat eq "" && [Demo] eq ""} { after idle rest::Off; return }
    }
    set way [Clear $steps $boat $wide $high $x0 $y0 $x1 $y1]
    if {$way eq ""} { after idle rest::Off; return }
    lassign $way steps x y
    place .bar -x $x -y $y -anchor sw -width $wide -height $bar
    set top [expr {$y - $bar - 6}]
    foreach w $above { place $w -x $x -y $top -anchor sw; incr top [expr {-[winfo reqheight $w] - 6}] }
    # With north up it says nothing.
    if {abs([lindex [::lookout::chart view] 3]) < 0.01} { place forget .compass } else { place .compass -x $x1 -y [expr {$y0 + [Way $steps 24]}] -anchor ne }
    place .rest -in .bar -x 0 -y 0 -relwidth 1 -relheight 1
    raise .rest
}
