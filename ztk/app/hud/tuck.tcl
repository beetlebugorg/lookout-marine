# On a narrow window the position is a line of its own below the numbers. After some
# seconds with no touch it slides out below the foot of the window, and the chart has
# its room. The numbers above it always stay.
#
#   tuck::start          the bar and its parts, once
#   tuck::away           1 while the line is away. The screen asks this in each layout,
#                        after it said with `tuck::may` if the window has such a line
#   tuck::may ON         1 for a narrow and upright window
#   tuck::back           the line comes back, and its time begins again
#
# A swipe up on the bar, a press on it, or the focus of the keyboard brings it back.
# A swipe down puts it away at once. It comes by itself when a finger moves the chart,
# because a person wants to read the position of the cross then. It never goes while the
# position is lost: that must stand on the screen.

namespace eval tuck {
    variable wait 15000
    variable may 0
    variable away 0
    variable timer ""
    # The y of the press on the bar, and 1 when it was a swipe or brought the line
    variable from ""
    variable used 0
    # The state of the position
    variable known ""
}

proc tuck::start {} {
    variable away 0
    foreach w [concat .bar .bar.turn [Parts .bar.numbers] .bar.strip .bar.strip.rule .bar.strip.strut] { bindtags $w [linsert [bindtags $w] 0 BarSwipe] }
    # A small line at the top edge says that there is more.
    frame .bar.grip
    ztk::class .bar.grip add grab
    bind .chart <<ChartMoved>> {+tuck::Hand %d}
    app::on .bar <<LookoutBoat>> tuck::Boat
    variable timer
    after cancel $timer
    set timer ""
}
proc tuck::Parts {w} { list $w {*}[concat {*}[lmap c [winfo children $w] { Parts $c }]] }

proc tuck::may {on} {
    variable may $on
    variable away
    variable timer
    # A screen on which nothing can go waits for nothing: a timer costs power.
    if {!$on || $away || [Needed]} { after cancel $timer; set timer ""; return }
    if {$timer eq ""} Later
}
proc tuck::away {} { variable may; variable away; expr {$may && ($away || ($::alarm::open ne "" && [tight])) && ![Needed]} }
# 1 for the smallest phones, and with the largest text. An alarm and the tray of the
# numbers go before the line there.
proc tuck::tight {} { expr {[winfo height .] < 600 || [letters::huge]} }
# Something else needs the line, or stands on it.
proc tuck::Needed {} { expr {$::hud::fixed ne "live" || ([change::on] && ![tight]) || [here::shown] || [page::shown]} }

proc tuck::Later {} {
    variable timer
    variable wait
    after cancel $timer
    set timer [after $wait tuck::Now]
}
proc tuck::Now {} {
    variable away
    variable may
    variable timer ""
    if {![winfo exists .bar] || !$may || $away || [Needed]} return
    if {[grab current] ne "" || [dict size $::chart::fingers] || [string match .bar* [focus]]} { Later; return }
    set away 1
    screen::layout
}
proc tuck::back {} {
    variable away
    variable timer
    after cancel $timer
    set timer ""
    if {!$away} { variable may; may $may; return }
    set away 0
    screen::layout
}
# The hand counts, and not the place of the cross: that changes with no hand too, when
# the chart turns or a panel comes.
proc tuck::Hand {kind} { if {$kind eq "touch"} back }
proc tuck::Boat {} {
    variable known
    if {$::hud::fixed eq $known} return
    set known $::hud::fixed
    back
}

# ---- The finger on the bar

bind BarSwipe <ButtonPress-1> { tuck::Press %Y }
bind BarSwipe <B1-Motion> { if {[tuck::Move %Y]} break }
bind BarSwipe <ButtonRelease-1> { if {[tuck::Let]} break }
bind BarSwipe <FocusIn> { tuck::back }

proc tuck::Press {y} { variable from $y; variable used 0; if {![away]} back }
proc tuck::Move {y} {
    variable from
    variable used
    variable may
    variable away
    if {$used || !$may || $from eq ""} { return $used }
    if {$y < $from - 12 && [away]} { back; set used 1 }
    if {$y > $from + 12 && ![away] && ![Needed]} { set used 1; set away 1; if {[string match .bar* [focus]]} { focus .chart }; screen::layout }
    return $used
}
# A press on the bar while the line is away only brings it: 1 says that it is no press
# on the thing under the finger.
proc tuck::Let {} {
    variable from ""
    variable used
    if {!$used && [away]} { back; set used 1 }
    return $used
}
