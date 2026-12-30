# The commands that have a key. The menu reads the same table.
#
#   commands::define ID TEXT KEY COMMAND ?chart? ?field?
#        KEY is such as "Shift+O". Ctrl is part of it, and on a Mac it is
#        Command. "" is no key, and F11 has no Ctrl.
#        With `chart` the command does nothing before a chart is open, and with
#        `picture` nothing where no picture is, and with `pictures` nothing when
#        the list of charts has none. With
#        `field` the key also works while a person types in a field. Each other
#        key belongs to the field then.
#   commands::run ID
#   commands::can ID       1 when the command does something now
#   commands::keys TOP     binds the keys in this window
#   commands::text ID      commands::key ID

namespace eval commands {
    # ID to {TEXT KEY COMMAND FLAGS}
    variable all {}
    variable names {Plus {plus equal KP_Add} Minus {minus KP_Subtract} Comma comma}
}

proc commands::define {id text key command args} {
    variable all
    dict set all $id [list $text $key $command $args]
}
proc commands::text {id} { variable all; lindex [dict get $all $id] 0 }
proc commands::key {id} { variable all; lindex [dict get $all $id] 1 }
proc commands::Has {id flag} { variable all; expr {$flag in [lindex [dict get $all $id] 3]} }

proc commands::can {id} {
    # Nothing works below the page of a computer that cannot draw. See `nodraw`.
    if {[winfo exists .nodraw]} { return 0 }
    # With no picture on the screen nobody would see the change, and it would stay for later.
    if {[Has $id picture] && 1 ni [lmap p [hud::pictures] { dict get $p active }]} { return 0 }
    if {[Has $id pictures] && [charts::WithPictures] eq ""} { return 0 }
    expr {![Has $id chart] || [chart::There]}
}
proc commands::run {id} {
    variable all
    if {[can $id]} { uplevel #0 [lindex [dict get $all $id] 2] }
}

proc commands::keys {top} {
    variable all
    foreach id [dict keys $all] {
        foreach sequence [Sequences [key $id]] { bind $top $sequence [list commands::Press $id %W] }
    }
}

proc commands::Press {id w} {
    if {![Has $id field] && [winfo class $w] in {Entry TEntry Text}} return
    run $id
}

# The events of a key. A letter also works with Caps Lock.
proc commands::Sequences {key} {
    variable names
    if {$key eq ""} return
    if {[string match F?* $key]} { return [list <Key-$key>] }
    set with [expr {[tk windowingsystem] eq "aqua" ? "Command" : "Control"}]
    set last [lindex [split $key +] end]
    set shift [string match Shift+* $key]
    if {$shift} { append with -Shift }
    if {[string length $last] == 1 && [string is alpha $last]} {
        set small [string tolower $last]
        set big [string toupper $last]
        return [expr {$shift ? [list <$with-Key-$big> <$with-Lock-Key-$small>] : [list <$with-Key-$small> <$with-Lock-Key-$big>]}]
    }
    lmap k [expr {[dict exists $names $last] ? [dict get $names $last] : [list $last]}] { string cat <$with-Key- $k > }
}

# The key as a person reads it in a menu
proc commands::label {id} {
    set key [key $id]
    if {$key eq "" || $key eq "F11"} { return $key }
    string cat [expr {[tk windowingsystem] eq "aqua" ? "Command+" : "Ctrl+"}] [string map {Plus + Minus - Comma ,} $key]
}

# ---- The commands

commands::define zoom-in "Zoom in" Plus {hud::Zoom 1} chart
commands::define zoom-out "Zoom out" Minus {hud::Zoom -1} chart
commands::define fit "Show all charts" 0 {::lookout::chart fit} chart
commands::define north "North up" Up hud::north chart
commands::define goto "Go to a place…" F goto::place
commands::define scale "Scale…" "" goto::scale chart
commands::define scheme "Next colors" L commands::Scheme
commands::define text "Text on the chart" T commands::Text chart
commands::define soundings "Depth numbers" Shift+S commands::Soundings chart
commands::define other "Everything on the chart" D commands::Other chart
commands::define picture "Next picture under the chart" I hud::NextPicture chart
commands::define alone "Only the picture" Shift+H hud::Alone picture
commands::define pictures "Add a picture…" Shift+I chart::choose
commands::define forget "Remove all pictures…" "" charts::ForgetPictures pictures
commands::define folder "Add a folder with charts…" O chart::folder
commands::define file "Add a file…" Shift+O chart::choose
commands::define charts Charts "" {page::open Charts}
commands::define boat "Boat data" "" {page::open "Boat data"}
commands::define vessels "Ships around you" "" table::open
commands::define licenses Licenses "" {page::open Licenses}
commands::define about "About Lookout Marine" "" {page::open About}
commands::define settings Settings Comma {page::open Settings} field
commands::define full "Full screen" [expr {[tk windowingsystem] eq "aqua" ? "" : "F11"}] window::full field

# Day, dusk, night, and day again
proc commands::Scheme {} {
    screen::scheme [dict get {day dusk dusk night night day} [::lookout::mariner get scheme]]
}
# Off when one of the three kinds of text shows, else all on
proc commands::Text {} {
    set on [expr {![shows text]}]
    ::lookout::mariner set names $on light-descriptions $on other-text $on
}
proc commands::Soundings {} { ::lookout::mariner set soundings [expr {[shows soundings] ? "off" : "on"}] }
proc commands::Other {} { ::lookout::mariner set category [expr {[shows other] ? "standard" : "other"}] }

# commands::shows text|soundings|other: 1 when the chart shows it now
proc commands::shows {id} {
    set other [expr {[::lookout::mariner get category] eq "other"}]
    switch $id {
        text { foreach k {names light-descriptions other-text} { if {[::lookout::mariner get $k]} { return 1 } }; return 0 }
        soundings {
            # "category" shows them with everything else.
            set now [::lookout::mariner get soundings]
            return [expr {$now eq "on" || ($now eq "category" && $other)}]
        }
        other { return $other }
    }
}
