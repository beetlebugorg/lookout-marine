# The numbers of the plugins, at the right of the depth. Only a wide window has the room.
#
#   hud::other ID NAME WORDS HEALTH   the number of a plugin: WORDS as "12.4 kn", or ""
#                                     with nothing known, and HEALTH as good, old, or none
#   hud::other ID                     it has none any more
#   hud::heard                        the ids of those that had a value since the plugin came
#   hud::given                        {ID {NAME WORDS HEALTH} ...}, for a page with all
#   hud::others ROOM                  the ids of at most ROOM cells in the bar
#
# They look like the numbers of the boat, with the name of the plugin in front: "Tides: Height".
# So no plugin can pass a number of its own as one of the boat. A press opens its panel.
#
# A number is in the bar from its first value on. Before it dashes would tell a new person
# nothing. One that lost its value stays, with dashes.

namespace eval hud {
    # ID -> {NAME WORDS HEALTH}
    variable all_others {}
    # The ids that had a value
    variable had {}
    # ID -> its frame
    variable places {}
    variable places_next 0
}

proc hud::other {id args} {
    variable all_others
    variable numbers
    variable had
    set was [heard]
    if {$args eq ""} {
        dict unset all_others $id
        dict unset had $id
    } else {
        dict set all_others $id $args
        if {[lindex $args 1] ne ""} { dict set had $id 1 }
    }
    if {![winfo exists $numbers]} return
    # The bar has other columns when one comes or goes.
    if {[heard] ne $was} { set ::screen::form ""; screen::layout }
    Other $id
}

# The name of a number with that of its plugin in front. Each has at most MOST letters, and a
# cut one ends with "…". A plugin of the app with the same name for both shows it one time.
# One of a stranger always shows both: it chooses both, so one alone could look like ours.
proc hud::Owned {id name {most 40}} {
    set plugin [plugin::Name $id]
    set ours [expr {[dict exists $::guest::all $id] && [dict get $::guest::all $id origin] eq "bundled"}]
    set all [expr {$ours && [string equal -nocase $plugin $name] ? [list $name] : [list $plugin $name]}]
    return [join [lmap t $all {
        if {[string length $t] > $most} { set t "[string trimright [string range $t 0 $most-2]]…" }
        set t
    }] ": "]
}

# All of them, in the order in which the person allowed the plugins
proc hud::given {} {
    variable all_others
    set all [dict filter $::guest::allowed script {id rights} { dict exists $all_others $id }]
    dict for {id rights} $all { dict set all $id [dict get $all_others $id] }
    return [dict merge $all $all_others]
}

proc hud::heard {} { variable had; lmap id [dict keys [given]] { if {![dict exists $had $id]} continue; set id } }

proc hud::others {room} {
    variable all_others
    variable places
    variable places_next
    variable numbers
    set show [lrange [heard] 0 [expr {min(3, $room) - 1}]]
    dict for {id f} $places { if {$id ni $show} { dict unset places $id; destroy $f } }
    foreach id $show {
        if {[dict exists $places $id]} continue
        set f $numbers.other[incr places_next]
        Frame $f [Owned $id [lindex [dict get $all_others $id] 0] 10]
        foreach p [list $f {*}[winfo children $f]] { bind $p <ButtonRelease-1> [list guest::open $id] }
        dict set places $id $f
        Other $id
    }
    return [lmap f [dict values $places] { winfo name $f }]
}

# The name in the bar of the plugin with the cell ID
proc hud::Called {id} {
    variable places
    variable all_others
    dict for {plugin f} $places { if {[winfo name $f] eq $id && [dict exists $all_others $plugin]} { return [Owned $plugin [lindex [dict get $all_others $plugin] 0] 10] } }
}

proc hud::Other {id} {
    variable places
    variable all_others
    # The frame of one that went can stand a moment longer, below an open page.
    if {![dict exists $places $id] || ![dict exists $all_others $id]} return
    set f [dict get $places $id]
    lassign [dict get $all_others $id] name words health
    set full [Owned $id $name]
    set name [Owned $id $name 10]
    # "12.4 kn" has its unit in small letters, and "075°" has none.
    regexp {^(\S*) ?(.*)$} $words -> text unit
    if {$text eq ""} { set text "– –" }
    Number $f $name $text [string range $unit 0 5] "" ""
    ztk::accessible $f.value -name "$full [expr {$words eq "" ? "not known" : $words}]"
    if {$health eq "old" && $words ne ""} {
        # An old number is thin and has a line below it, as those of the boat.
        app::class $f.value add old
        place $f.dash -in $f.value -relx 0 -rely 1 -y -2 -relwidth 1 -height 2
        ztk::accessible $f.value -name "$full $words, old"
    }
}
