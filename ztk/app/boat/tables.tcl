# The tables of the plugins, for example the vessels around the boat.
#
# A plugin declares the columns, and the core sorts the rows: one with an alarm
# stays at the top. A phone has no room for eight columns, so each row is a name
# with a line of text, and what the list is sorted by stands at its right side.
#
#   table::open ?PLUGIN KEY?     the page of one table, or of the first one
#   table::Links MENU            a row for each table that belongs to a page
#   table::text TYPE VALUE       a value for a person

namespace eval table {
    # What `lookout::table list` said, and the rows of the open table
    variable all {}
    variable rows {}
    variable known 0
    # {PLUGIN KEY} of the table that is open, the column it is sorted by, and
    # which way
    variable at {}
    variable sort ""
    variable down 0
    variable turn 0
    variable next ""
    # When the table was opened. A plugin fills it a moment later, so for this many
    # milliseconds an empty table says nothing.
    variable opened 0
    variable patience 1500
    # The words of a sailor for the short ones of a plugin: the button that
    # sorts, and the text with the value
    variable words {
        Ship {Name "%s"} Vessel {Name "%s"} Range {Distance "%s away"} Bearing {Bearing "bearing %s"} SOG {Speed "%s"}
        CPA {Passes "passes at %s"} TCPA {Time "in %s"} Heard {Heard "heard %s ago"}
    }
    # Why a ship passes at no distance, by the words of the plugin (plugins/ais/cpa.zig)
    variable passes {away "moves away" steady "keeps its distance" unknown "pass not known"}
}

page::define Table table::Page table::Title

proc table::open {{plugin ""} {key ""}} { page::open Table $plugin $key }

proc table::Find {plugin key} {
    variable all
    foreach t $all { if {$plugin in [list "" [dict get $t plugin]] && $key in [list "" [dict get $t key]]} { return $t } }
}
# The core says "AIS Targets", and a person sees ships.
proc table::Name {t} { expr {[dict get $t title] eq "AIS Targets" ? "Ships around you" : [dict get $t title]} }

# What sends with this number, the MMSI. Not each one is a ship: a person in the
# water sends too. The first digits say it, by ITU-R M.585. The number of a coast
# station begins with 00, and the core gives it as a number of seven digits.
proc table::Kind {number} {
    switch -glob [format %09d [scan $number %d]] {
        970* { return "Rescue transmitter" }
        972* { return "Person in the water" }
        974* { return "Emergency beacon" }
        99* { return "Buoy or beacon" }
        111* { return "Rescue aircraft" }
        00* { return "Coast station" }
    }
    return Ship
}

# If the words are the kind of a distress signal, which the plugin says in place of a
# name (plugins/ais/distress.zig)
proc table::Distress {words} { expr {$words in [lmap n {970000000 972000000 974000000} { Kind $n }]} }

# One with no name has its number. The list, the report, and the alarm say it in
# one way.
proc table::Called {name} {
    if {![regexp {^(?:MMSI |AtoN )?(\d{7,9})$} $name - number]} { return $name }
    string cat [Kind $number] " " [format %09d [scan $number %d]]
}
proc table::Title {plugin key} { set t [Find $plugin $key]; expr {$t eq "" ? "Ships around you" : [Name $t]} }

# ---- What the core says

# A plugin sends new rows each second while its table is open.
proc table::Ask {} {
    variable next
    variable at
    variable turn
    variable sort
    variable down
    after cancel $next
    set next ""
    incr turn
    if {[page::at] ne "Table"} { Shut; return }
    set next [after 1000 table::Ask]
    if {$at eq ""} { ::lookout::table list -command [list table::Known $turn]; return }
    # A new chart starts the plugins again, and they forget what is open.
    ::lookout::table open {*}$at 1
    ::lookout::table rows {*}$at -sort $sort -down $down -command [list table::Got $turn]
}

proc table::Known {mine status value args} {
    variable all
    variable known
    variable at
    variable sort
    variable down
    variable turn
    if {$mine != $turn || $status ne "ok"} return
    set all $value
    set t [Find {*}[lrange [lindex $::page::trail end] 1 2]]
    if {$t eq ""} { set known 1; page::refresh; return }
    set at [list [dict get $t plugin] [dict get $t key]]
    set sort [dict get $t sort]
    set down [dict get $t down]
    variable opened [clock milliseconds]
    Ask
}

proc table::Got {mine status value args} {
    variable rows
    variable known
    variable turn
    if {$mine != $turn} return
    # The plugin can stop while its table is open.
    if {$status ne "ok"} { Shut; set value {} } elseif {!$known && $value eq ""} {
        variable opened
        variable patience
        variable next
        if {[clock milliseconds] - $opened < $patience} { after cancel $next; set next [after 60 table::Ask]; return }
    }
    if {$known && $value eq $rows} return
    set known 1
    set rows $value
    page::refresh
}

proc table::Shut {} {
    variable at
    variable rows {}
    variable known 0
    # The bar can show the ships too, and then the plugin goes on.
    if {$at ne "" && !($at eq $::ships::list && [ships::needs])} { ::lookout::table open {*}$at 0 }
    set at ""
}

# ---- The page

proc table::Page {plugin key} {
    variable next
    variable known
    variable rows
    variable sort
    variable down
    variable words
    if {$next eq ""} { set next [after idle table::Ask] }
    set t [Find $plugin $key]
    if {$t eq "" || !$known} {
        if {$known} { page::say "To see ships, turn on the plugin \"Ships (AIS)\"." }
        return
    }
    set columns [dict get $t columns]
    if {$rows eq ""} {
        page::say "No ships yet. They come from the AIS of your boat. Connect it in \"Boat data\"."
        page::to "Boat data" "" [plugin::Linked] {page::go "Boat data"}
        return
    }
    if {[llength $rows] > 1} { page::pick "" "" [Choices $columns] $sort table::Sort }
    foreach row [Known? $columns $rows] { Row $columns $row }
}

# Sorted by the pass, a ship whose pass nobody knows stands above those that move away: it
# can still come close. The core puts both at the end, as they have no number. An alarm
# keeps its place at the top.
proc table::Known? {columns rows} {
    variable sort
    set keys [lmap c $columns { dict get $c key }]
    set at [lsearch -exact $keys pass]
    if {$at < 0 || $sort ni {cpa tcpa}} { return $rows }
    set places {}
    set unknown {}
    set rest {}
    foreach row $rows n [lseq [llength $rows]] {
        set cells [dict get $row cells]
        set pass [lindex $cells $at]
        if {$pass eq "ahead" || [lindex $cells [lsearch -exact $keys state]] eq "alarm"} continue
        lappend places $n
        if {$pass eq "unknown"} { lappend unknown $row } else { lappend rest $row }
    }
    foreach n $places row [concat $unknown $rest] { lset rows $n $row }
    return $rows
}

# The name, the distances, and the times: four fit beside each other.
proc table::Choices {columns} {
    variable words
    variable sort
    variable down
    set out {}
    foreach c $columns {
        dict with c {}
        if {[llength $out] == 8 || $key eq "heard" || $type ni {text distance duration} || ($type eq "text" && $out ne "")} continue
        set text [expr {[dict exists $words $label] ? [lindex [dict get $words $label] 0] : $label}]
        if {$key eq $sort} { append text [expr {$down ? " ↓" : " ↑"}] }
        lappend out $key $text
    }
    return $out
}

# A second press on the same one turns the order.
proc table::Sort {key} {
    variable sort
    variable down
    set down [expr {$key eq $sort && !$down}]
    set sort $key
    page::refresh
    Ask
}

# What the list is sorted by stands at the right side, and not in the line once more. The
# pass needs more words, so it begins the line, and the distance is at the right.
proc table::Row {columns row} {
    variable words
    variable passes
    variable sort
    variable rows
    set side [expr {$sort in {cpa tcpa} ? "range" : $sort}]
    set name ""
    set number ""
    set parts {}
    set right ""
    set flag ""
    set pass ""
    foreach c $columns value [dict get $row cells] {
        if {$value eq ""} continue
        dict with c {}
        set text [text $type $value]
        if {$type eq "flag"} { set flag $value; continue }
        if {$key eq "pass"} { if {[dict exists $passes $value]} { set pass [dict get $passes $value] }; continue }
        if {$type eq "text"} {
            if {$name eq ""} { set name [Called $text]; set alike [Alike $value $columns $key] } else { set number [string trim "$label $text"] }
            if {$key eq $side && $number ne ""} { set right $text }
            continue
        }
        if {$key eq $side} { set right $text }
        set said [expr {[dict exists $words $label] ? [format [lindex [dict get $words $label] 1] $text] : "$label $text"}]
        if {$key eq "cpa"} { set pass $said } elseif {$key eq "tcpa"} { append pass ", $said" } elseif {$key eq $side} { set held [llength $parts]; set aside $said } else { lappend parts $said }
    }
    # An alarm takes the right side.
    if {$flag ne "" && [info exists aside]} { set parts [linsert $parts $held $aside] }
    # Two ships with one name have their numbers here. The page of a ship always has it.
    if {$number ne "" && $alike > 1} { lappend parts $number }
    # A person in the water does not pass: the boat goes there.
    if {[Distress [lindex [split $name ,] 0]]} { set pass "" }
    if {$pass ne ""} { set parts [expr {$sort in {cpa tcpa} ? [linsert $parts 0 $pass] : [linsert $parts end $pass]}] }
    # A line breaks between two parts, and never between a number and its unit.
    set line [string map [list ", " ", " " " \u00a0] [join $parts ", "]]
    set line [string toupper [string index $line 0]][string range $line 1 end]
    if {$flag eq "alarm"} { set right Alarm } elseif {$flag ne ""} { set right [string totitle $flag] }
    set at [dict get $row at]
    page::to [expr {$name eq "" ? "No name" : $name}] $line $right [expr {$at eq "" ? "" : [list table::Go [dict get $row id] {*}$at]}] [expr {$flag ne ""}]
}

# How many rows have this in the column KEY
proc table::Alike {value columns key} {
    variable rows
    set at [lsearch -exact [lmap c $columns { dict get $c key }] $key]
    llength [lsearch -all -exact [lmap r $rows { lindex [dict get $r cells] $at }] $value]
}

# Shows it on the chart, with what the chart knows about it. The page goes on a
# narrow window, where it covers the chart.
proc table::Go {id lon lat} {
    variable at
    set plugin [lindex $at 0]
    if {[screen::beside] eq ""} page::close
    motion::go $lon $lat
    # The chart gives a symbol the name PLUGIN/ID.
    pick::object $plugin/$id [expr {[winfo width .chart] / 2}] [expr {[winfo height .chart] / 2}]
}

# The core gives meters, meters per second, degrees, and seconds.
proc table::text {type value} {
    # A plugin can send a word in place of a number.
    if {$type eq "text" || ![string is double -strict $value]} { return $value }
    switch $type {
        distance { hud::Miles $value }
        speed { format "%.1f kn" [expr {$value * 1.9438445}] }
        bearing { format "%03d°" [expr {round($value) % 360}] }
        duration {
            if {$value < 0} { return "the past" }
            if {$value < 60} { return "[expr {round($value)}] s" }
            set m [expr {round($value / 60.0)}]
            expr {$m < 60 ? "$m min" : [format "%d h %02d min" [expr {$m / 60}] [expr {$m % 60}]]}
        }
        default { plugin::Short $value }
    }
}
