# The servers and gateways that say on the network of the boat that they are
# there. A press adds one, so nobody has to type an address.
#
#   nearby::Of TYPES     what answers now: a list of {type T name N host H port P}
#
# The search runs only while the page "Boat data" is open. The app keeps the name
# of a server and not its number, because a number can change each day.
#
# A plugin says what to look for. `src/nearby.zig` has the list of the types that
# the app may look for, as iOS wants it in its Info.plist too.

namespace eval nearby {
    # TYPE to the handle of its search, and the handle of each open question
    variable search {}
    variable asks {}
    # "TYPE/NAME" to {type T name N host H port P}, and how often it was seen:
    # one server answers on each network that the computer has.
    variable found {}
    variable seen
    array set seen {}
    # What the system says when it cannot search
    variable why ""
    # The page says one time that there is no search, and not at each list.
    variable told 0
}

proc nearby::Of {types} {
    variable search
    variable found
    foreach type $types {
        if {[dict exists $search $type]} continue
        if {![dict size $search]} { after 500 nearby::Watch }
        # A system with no search, and a type that is not on the list, give an error.
        if {[catch {::ztcl::device services browse $type -command [list nearby::Saw $type]} handle]} { set handle "" }
        dict set search $type $handle
    }
    lmap {key one} $found { if {[dict get $one type] ni $types || [dict get $one host] eq ""} continue; set one }
}

# The page has closed: no search goes on, and what it found is not known any more.
proc nearby::Watch {} {
    variable search
    if {[page::at] eq "Boat data"} { after 500 nearby::Watch; return }
    Stop
}
proc nearby::Stop {} {
    variable search
    variable asks
    variable found {}
    variable why ""
    variable seen
    after cancel nearby::Watch
    foreach handle [list {*}[dict values $search] {*}[dict values $asks]] { if {$handle ne ""} { catch {::ztcl::device cancel $handle} } }
    set search {}
    set asks {}
    array unset seen
}

proc nearby::Saw {type answer} {
    variable search
    variable asks
    variable found
    variable seen
    variable why
    if {![dict exists $search $type]} return
    if {[dict exists $answer error]} {
        dict set search $type ""
        # For a person who repairs it. A sailor can do nothing with these words.
        if {$why eq ""} { puts stderr "no search for instruments: [dict get $answer error]" }
        set why [dict get $answer error]
        page::refresh "Boat data"
        return
    }
    foreach what {found lost} { if {[dict exists $answer $what]} { set name [dict get $answer $what]; break } }
    set key $type/$name
    if {$what eq "lost"} {
        if {![info exists seen($key)] || [incr seen($key) -1] > 0} return
        unset seen($key)
        dict unset found $key
        page::refresh "Boat data"
        return
    }
    if {[incr seen($key)] > 1} return
    dict set found $key [dict create type $type name $name host "" port 0]
    if {![catch {::ztcl::device services resolve $name $type -command [list nearby::Is $key]} handle]} { dict set asks $key $handle }
}

proc nearby::Is {key answer} {
    variable asks
    variable found
    dict unset asks $key
    if {![dict exists $found $key] || ![dict exists $answer resolved] || [dict get $answer port] < 1} return
    dict set found $key host [string trimright [dict get $answer host] .]
    dict set found $key port [dict get $answer port]
    page::refresh "Boat data"
}

# ---- The rows below a list of connections

# S is the setting of plugin ID.
proc nearby::Rows {id s} {
    variable why
    dict with s {}
    set types [lmap one $services { dict get $one type }]
    if {$types eq "" || ($max && [llength $value] >= $max)} return
    set all [Of $types]
    set new {}
    foreach one $all { if {![Has $value $one]} { lappend new $one } }
    variable told
    if {$why ne "" && !$told} {
        # One search can fail while another one finds a server.
        variable found
        if {[lsearch -exact -not [lmap one [dict values $found] { dict get $one host }] ""] < 0} {
            page::say "This device finds no instruments by itself. Add each one with its address."
        } else {
            page::say "This device cannot look for every kind of instrument. Add a missing one with its address."
        }
        set told 1
    }
    if {$new eq ""} return
    page::head "On the network of the boat"
    foreach one $new {
        page::to [dict get $one name] "[dict get $one host], port [dict get $one port]" Add [list nearby::Add $id $key $one] 0 ""
    }
}

proc nearby::Has {items one} {
    foreach i $items {
        if {[string trimright [string tolower [dict get $i host]] .] eq [string tolower [dict get $one host]] && [dict get $i port] == [dict get $one port]} { return 1 }
    }
    return 0
}

proc nearby::Add {id key one} {
    set s [plugin::Setting $id $key]
    if {$s eq "" || [Has [dict get $s value] $one]} return
    set item {}
    foreach f [dict get $s fields] { dict set item [dict get $f key] [dict get $f default] }
    foreach what [dict get $s services] { if {[dict get $what type] eq [dict get $one type]} { set item [dict merge $item [dict get $what values]] } }
    foreach name {name host port} { dict set item $name [dict get $one $name] }
    plugin::Save $id $key "" $item
}
