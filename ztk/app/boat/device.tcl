# The position of the phone, the tablet, or the computer that the app runs on, for a
# boat with no instruments.
#
#   receiver::Rows       the switch on the page "Boat data"
#   receiver::start      goes on at a start, when it was on the last time
#   receiver::who        device, boat, or "" with no live position
#
# It begins only when a person puts the switch on. The core decides if it counts: an
# instrument of the boat goes before it, and the two never mix (lookout_device_fix).
# The word before the position says which one it is, and the app says each change.
#
# `::ztcl::device location -command CMD` gives a handle, and then a dict for each
# position: lat, lon, accuracy in meters, age in seconds, and course and speed
# when it knows them. The age is by a clock that nobody sets, as that of a satellite and
# that of a tablet can be minutes apart. Or `error REASON`: `denied` when the person said no,
# `off` when the system has it switched off. `::ztcl::device cancel HANDLE` ends it.

namespace eval receiver {
    variable handle ""
    # What the system said last: "" for nothing yet, ok, rough, denied, off, or none
    variable state ""
    variable accuracy 0
    # Who gave the last live position
    variable from ""
    variable quiet ""
}

# A system with no such thing has no switch for it.
proc receiver::can {} {
    expr {![catch {::ztcl::device location available} is] && $is}
}

proc receiver::start {} {
    app::on . <<LookoutBoat>> receiver::Look
    if {[::lookout::setup position] && [can]} Begin
}

proc receiver::Begin {} {
    variable handle
    variable state ""
    if {$handle ne ""} return
    if {[catch {::ztcl::device location -command receiver::Got} handle]} { set handle ""; set state none }
}

proc receiver::End {} {
    variable handle
    variable state ""
    if {$handle ne ""} { catch {::ztcl::device cancel $handle} }
    set handle ""
    ::lookout::boat device off
}

proc receiver::Switch {on} {
    ::lookout::setup position $on
    if {$on} Begin else End
    page::refresh "Boat data"
}

proc receiver::Got {fix} {
    variable handle
    variable state
    variable accuracy
    # One that was on its way when the switch went off
    if {$handle eq ""} return
    set before [list $state $accuracy]
    if {[dict exists $fix error]} {
        set state [expr {[dict get $fix error] in {denied off} ? [dict get $fix error] : "none"}]
    } else {
        dict with fix {}
        set state [expr {$accuracy > 500 ? "rough" : "ok"}]
        set more {}
        foreach key {course speed} { if {[info exists $key]} { lappend more -$key [set $key] } }
        ::lookout::boat device $lon $lat $accuracy -age [expr {max(0, $age)}] {*}$more
    }
    if {$before ne [list $state $accuracy]} { page::refresh "Boat data" }
}

proc receiver::who {} {
    set now [::lookout::boat position]
    if {[dict get $now state] ne "live"} { return "" }
    expr {[dict exists $now accuracy] ? "device" : "boat"}
}

# A person must know when another one gives the position.
proc receiver::Look {} {
    variable from
    variable quiet
    set now [who]
    if {$now in [list "" $from]} return
    set before $from
    set from $now
    page::refresh "Boat data"
    if {$before eq ""} return
    set text [expr {$now eq "device" ? "No position from the boat. This device gives it now." : "The boat gives the position again."}]
    screen::note $text
    ztk::announce $text -politeness assertive
    after cancel $quiet
    set quiet [after 8000 [list receiver::Quiet $text]]
}

# Only its own words go, and not those that came after them.
proc receiver::Quiet {text} { if {[winfo exists .note.text] && [.note.text cget -text] eq $text} { screen::note "" } }

proc receiver::Rows {} {
    if {![can]} return
    page::head "This device"
    page::on "Use its position" [Words] [::lookout::setup position] receiver::Switch
    page::say "An instrument of the boat always goes first."
}

proc receiver::Words {} {
    variable state
    variable accuracy
    if {![::lookout::setup position]} { return "For a boat that gives no position" }
    switch $state {
        "" { return "Looks for the position…" }
        denied { return "The system does not allow it. You can change that in its settings." }
        off { return "The system has its location switched off." }
        none { return "This device finds no position." }
        rough { return "It knows its place only to about [hud::Miles $accuracy]. That is too far off for a chart." }
    }
    switch [who] {
        device { return "Gives the position now, right to about [expr {max(1, round($accuracy))}] m" }
        boat { return "Ready. The boat gives the position now." }
    }
    return "Looks for the position…"
}
