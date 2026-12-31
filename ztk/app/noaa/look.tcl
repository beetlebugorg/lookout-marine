# The charts from NOAA that load by themselves: the app says what the screen
# shows, and the core gets the charts for it (`lookout::noaa look`).
#
#   looks::start    follows the chart
#   looks::Switch   the switch on the page of NOAA, with one line of state

namespace eval looks {
    # The chart rests for this long before the app asks, in milliseconds. With a
    # boat that the chart follows it never rests, so it does not wait longer than
    # the second number.
    variable rests {700 5000}
    variable since 0
    # 1 when a person takes a network that can cost money, until the app ends
    variable costs 0
    # 1 from the agreement at the first start until the overview charts are here
    variable overview 0
    # What the device said of the network last
    variable network ""
}

proc looks::start {} {
    variable since 0
    app::on . <<LookoutView>> looks::Moved
    # Another network can end the wait, or begin it, while the chart is still. A
    # device that cannot say it gives an error, and there the chart asks.
    catch { ::ztcl::device watch network -command looks::Network }
    Moved
}

proc looks::On {} {
    set s [::lookout::noaa state]
    expr {$s ne "" && [dict get $s looks]}
}

# 1 while the charts truly load by themselves, so nobody has to hear of an old
# edition. A look that has not begun brings nothing yet.
proc looks::Comes {s} { expr {[dict get $s looks] && [dict get $s look] eq "getting"} }

proc looks::Moved {} {
    variable rests
    variable since
    set now [clock milliseconds]
    if {!$since} { set since $now }
    after cancel looks::Ask
    after [expr {max(0, min([lindex $rests 0], $since + [lindex $rests 1] - $now))}] looks::Ask
}

# With 0 the core loads nothing. It says only what this place lacks, by the list
# on this device.
proc looks::Ask {} {
    variable since 0
    variable overview
    # A new person sees no word on charts that are not here before the choice is made.
    if {!$overview && ![On] && ([winfo exists .start] || [setup::on])} return
    if {$overview && ![On]} {
        set s [::lookout::noaa state]
        if {$s ne "" && [dict get $s look] eq "done"} { set overview 0 }
    }
    ::lookout::noaa look [expr {[Costly] ? 0 : [On] ? 1 : $overview ? "overview" : 0}]
    page::refresh Waters
}

# Gets the overview charts of all waters, one time: about 100, and small.
proc looks::Overview {} {
    variable overview 1
    Ask
}

proc looks::Network {state} {
    variable network
    if {$state eq $network} return
    set network $state
    Save
    Moved
}

# The list of NOAA has 10 MB, so the look for new editions waits for a free network.
proc looks::Save {} { ::lookout::noaa saves [Costly] }

# 1 when the network can cost money, or the person asked the device to save it.
# A device that cannot say it has a network that is free.
proc looks::Costly {} {
    variable costs
    if {$costs || [catch { ::ztcl::device network } n] || ![string is dict $n]} { return 0 }
    expr {[dict getdef $n connected 0] && ([dict getdef $n metered 0] || [dict getdef $n constrained 0])}
}
proc looks::Pay {} { variable costs 1; Save; Ask }

proc looks::Turn {on} {
    if {$on && !$::noaa::agreed && ![noaa::here]} { noaa::agree looks::Agreed; return }
    ::lookout::noaa looks $on
    Moved
}
proc looks::Agreed {} { Turn 1 }

# Stop ends all of it. What a person stopped does not begin again by itself.
proc looks::Stop {} {
    ::lookout::noaa stop
    variable overview 0
    if {![On]} return
    Turn 0
    if {[page::at] ne "Waters"} { screen::note "Automatic charts are off. Turn them on in Charts from NOAA." }
    page::refresh Waters
}

proc looks::Switch {s} {
    page::on "Get charts as I move the map" "Free, U.S. waters only" [dict get $s looks] looks::Turn
    if {![dict get $s looks]} return
    page::say [Words $s]
    if {[Costly]} { page::buttons {{"Use it until I close Lookout" looks::Pay}} }
}

# The worst one, and never two.
proc looks::Words {s} {
    set look [dict get $s look]
    if {$look eq "store"} { return "Charts can't be saved. Is this device full?" }
    if {$look eq "full"} { return "This device is almost full. Free some space to get more charts." }
    if {$look eq "refused"} { return "[string toupper [noaa::Source] 0 0] does not answer. Trying again in [Soon [dict get $s again]]." }
    if {$look eq "network"} { return "Waiting for the network. The charts on this device stay." }
    if {[Costly]} { return "Paused: this network may cost money." }
    if {![dict get $s catalog]} { return "Asking [noaa::Source] for the list of charts…" }
    if {$look eq "getting"} {
        set n [dict get $s lacks]
        return [expr {$n ? "Getting [charts::Count $n chart] for this place." : "Getting more charts."}]
    }
    if {$look eq "stopped"} { return "You stopped it." }
    if {$look eq "off"} { return "Checking this place…" }
    if {[dict get $s lacks]} { return "[charts::Count [dict get $s lacks] chart] for this place could not be downloaded." }
    set n 0
    set size 0
    foreach x [::lookout::library list] { if {[dict get $x noaa]} { incr n [dict get $x charts]; incr size [dict get $x size] } }
    # At sea there is no new list, and then nobody knows what NOAA has now.
    set at [dict get $s listed]
    set by [expr {[clock seconds] - $at > 2 * 86400 ? ", by the list of [string trim [clock format $at -format {%e %B %Y}]]" : ""}]
    return "All charts for this place are here$by.[expr {$n ? " [charts::Count $n chart] on this device, [charts::Size $size]." : ""}]"
}
proc looks::Soon {seconds} { expr {$seconds < 60 ? "a moment" : [charts::Count [expr {($seconds + 59) / 60}] minute]} }
