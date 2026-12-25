# The numbers of the plugins, at the right of the depth. Only a wide window has the room.
#
#   hud::other ID NAME WORDS HEALTH   the number of a plugin: WORDS as "12.4 kn", or ""
#                                     with nothing known, and HEALTH as good, old, or none
#   hud::other ID                     it has none any more
#   hud::given                        {ID {NAME WORDS HEALTH} ...}, for a page with all
#   hud::others FREE                  the frames for a window with FREE points
#
# They look like the numbers of the boat. A press opens the panel of the plugin.

namespace eval hud {
    # ID -> {NAME WORDS HEALTH}
    variable all_others {}
    # ID -> its frame
    variable places {}
    variable places_next 0
}

proc hud::other {id args} {
    variable all_others
    variable numbers
    set was [dict keys $all_others]
    if {$args eq ""} { dict unset all_others $id } else { dict set all_others $id $args }
    if {![winfo exists $numbers]} return
    # The bar has other columns when one comes or goes.
    if {[dict keys $all_others] ne $was} screen::layout
    Other $id
}

# All of them, in the order in which the person allowed the plugins
proc hud::given {} {
    variable all_others
    set all [dict filter $::guest::allowed script {id rights} { dict exists $all_others $id }]
    dict for {id rights} $all { dict set all $id [dict get $all_others $id] }
    return [dict merge $all $all_others]
}

proc hud::others {free} {
    variable all_others
    variable places
    variable places_next
    variable numbers
    set room [expr {$free >= 1060 ? min(3, int($free - 1040) / 160) : 0}]
    set show [lrange [dict keys [given]] 0 [expr {$room - 1}]]
    dict for {id f} $places { if {$id ni $show} { dict unset places $id; destroy $f } }
    foreach id $show {
        if {[dict exists $places $id]} continue
        set f $numbers.other[incr places_next]
        Frame $f [lindex [dict get $all_others $id] 0]
        foreach p [list $f {*}[winfo children $f]] { bind $p <ButtonRelease-1> [list guest::open $id] }
        dict set places $id $f
        Other $id
    }
    return [dict values $places]
}

proc hud::Other {id} {
    variable places
    variable all_others
    if {![dict exists $places $id]} return
    set f [dict get $places $id]
    lassign [dict get $all_others $id] name words health
    set name [string range $name 0 11]
    # "12.4 kn" has its unit in small letters, and "075°" has none.
    regexp {^(\S*) ?(.*)$} $words -> text unit
    if {$text eq ""} { set text "– –" }
    Set $f.name -text $name
    Number $f $name $text [string range $unit 0 5] "" 0 0
    if {$health eq "old" && $words ne ""} {
        # An old number is thin and has a line below it, as those of the boat.
        app::class $f.value add old
        place $f.dash -in $f.value -relx 0 -rely 1 -y -2 -relwidth 1 -height 2
        ztk::accessible $f.value -name "$name $words, old"
    }
}
