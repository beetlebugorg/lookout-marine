# The report: what the chart has at a place, in words.
#
#   pick::ask X Y ?symbol?   asks for the place at X Y of the chart, and shows
#                            it. With `symbol` it shows only a vessel or another
#                            symbol of a plugin, and closes when there is none.
#   pick::object ID ?X Y?    shows the symbol ID of a plugin, or the one at X Y
#   pick::close
#   pick::shown          1 while the report is there
#
# A vessel or another symbol of a plugin comes before the objects of the chart.
# "Data of the chart" opens a fold with each attribute as the chart file has it. The
# up and down arrows go through the objects.
# Its card stays with it: it has the newest values, and goes with the vessel.
# On a wide window the report is a card beside the object, and moves with it.
# On a narrow one it is a sheet above the numbers (app/screen.tcl places both).

namespace eval pick {
    variable card .report
    variable things {}
    variable index 0
    # The place that a person asked for. An answer for an older one is late.
    variable turn 0
    # 1 while the fold with the data of the chart is open
    variable fold 0
    # Where it is on the screen, until the report has its place
    variable touched ""
    # The symbol of a plugin that the card shows, what it said, when the card
    # asks again, and how often it got no answer
    variable symbol ""
    variable said ""
    variable next ""
    variable missed 0
    # The words of a sailor for the short ones of a plugin
    variable words {
        SOG {Speed "%s"} COG {Course "%s"} HDG {Heading "%s"} Age {"Last report" "%s ago"}
        CPA {"Passes at" "%s"} TCPA {"Passes in" "%s"}
    }
}

proc pick::shown {} { variable card; winfo exists $card }

proc pick::ask {x y {only ""}} {
    variable turn
    variable touched
    incr turn
    set touched [list $x $y]
    ::lookout::pick symbol $x $y -command [list pick::Symbol $turn $x $y $only]
}

proc pick::object {id {x ""} {y ""}} {
    variable turn
    variable touched
    incr turn
    set touched [expr {$x eq "" ? "" : [list $x $y]}]
    ::lookout::pick symbol -id $id -command [list pick::Symbol $turn $x $y object]
}

proc pick::Symbol {mine x y only status value args} {
    variable turn
    if {$mine != $turn} return
    if {$status eq "ok" && $value ne ""} { Live $value; return }
    # A plugin can have other names for its symbols than for its rows.
    if {$only eq "object" && $x ne ""} { ask $x $y symbol; return }
    if {$only ne ""} { close; return }
    ::lookout::chart place $x $y -command [list pick::Place $mine]
}

# ---- A symbol that moves

proc pick::Live {value} {
    variable symbol
    variable said
    variable missed 0
    set said $value
    Show [list [Thing $value]] [dict get $value lon] [dict get $value lat]
    set symbol [dict get $value id]
    Later
}

# The same form as an object of the chart. How near a vessel comes stands first,
# and a line that only repeats the title goes.
proc pick::Thing {value} {
    variable words
    set first {}
    set rest {}
    foreach row [dict get $value rows] {
        if {[lindex $row 0] in {CPA TCPA}} { lappend first $row } elseif {[join $row] ne [dict get $value title]} { lappend rest $row }
    }
    set rows [lmap row [concat $first $rest] {
        lassign $row name text
        lassign [dict getdef $words $name [list $name %s]] name form
        list label $name value [string map [list %s $text] $form] depth 0 file ""
    }]
    dict create title [dict get $value title] rows $rows
}

# Writes only the lines with a new value, so a person who reads further down
# stays there. It gives 0 when the card has other lines now.
proc pick::Renew {old new} {
    variable card
    set lines {}
    set n 0
    foreach a [dict get $old rows] b [dict get $new rows] {
        if {$a eq "" || $b eq "" || [dict get $a label] ne [dict get $b label]} { return 0 }
        lassign [list [dict get $a value] [dict get $b value]] was is
        if {[string first \n "[dict get $a label]$was$is"] >= 0} { return 0 }
        incr n 2
        if {$was ne $is} { lappend lines $n $is }
    }
    $card.title configure -text [dict get $new title]
    $card.rows configure -state normal
    foreach {n text} $lines { $card.rows replace $n.0 $n.end $text value }
    $card.rows configure -state disabled
    return 1
}

proc pick::Later {} {
    variable next
    after cancel $next
    set next [after 1000 pick::Again]
}

proc pick::Again {} {
    variable turn
    variable symbol
    ::lookout::pick symbol -id $symbol -command [list pick::News $turn]
}

proc pick::News {mine status value args} {
    variable turn
    variable said
    variable missed
    variable things
    variable place
    if {$mine != $turn} return
    if {$status ne "ok" || $value eq ""} {
        # A new chart starts the plugins again, and that takes a moment.
        if {[incr missed] < 3} { Later; return }
        set title [dict get $said title]
        close
        screen::note "[expr {$title eq "" ? "This symbol" : $title}] is no longer on the chart."
        return
    }
    set missed 0
    Later
    if {$value eq $said} return
    set said $value
    set old [lindex $things 0]
    set new [Thing $value]
    set things [list $new]
    if {![Renew $old $new]} Fill
    set place [list [dict get $value lon] [dict get $value lat]]
    ::lookout::chart pin report {*}$place
    screen::layout
}

proc pick::Place {mine status value args} {
    variable turn
    if {$mine != $turn || $status ne "ok"} return
    ::lookout::pick at {*}$value -command [list pick::Objects $mine $value]
}

proc pick::Objects {mine at status value args} {
    variable turn
    if {$mine != $turn} return
    if {$status ne "ok"} { set value [list [dict create title "The report did not open" subtitle $value]] }
    if {$value eq ""} { set value [list [dict create title "Nothing here" subtitle "The chart says nothing about this place."]] }
    Show $value {*}$at
}

proc pick::Show {list lon lat} {
    variable card
    variable things $list
    variable index 0
    variable place [list $lon $lat]
    variable fold 0
    variable symbol ""
    variable next
    after cancel $next
    if {![winfo exists $card]} Make
    # The page would cover the card.
    if {[winfo exists .page] && [screen::beside] eq ""} page::close
    ::lookout::chart pin report $lon $lat
    Fill
    screen::layout
}

proc pick::Make {} {
    variable card
    frame $card
    ztk::class $card add card
    label $card.title -anchor w -justify left
    ztk::class $card.title add title
    label $card.sub -anchor w -justify left
    ztk::class $card.sub add sub
    button $card.close -image icon-close -width 44 -height 44 -command pick::close
    ztk::accessible $card.close -name "Close the report"
    # A ring around the object. The fingers go through it.
    frame .mark
    ztk::class .mark add mark
    chart::over .mark
    text $card.rows -wrap word -state disabled -highlightthickness 0 -borderwidth 0 -padx 0 -pady 0 -cursor "" -yscrollcommand [list pick::Scrolled $card.bar] -width 10 -height 4
    ztk::class $card.rows add report
    ztk::accessible $card.rows -name "What the chart says"
    scrollbar $card.bar -command [list $card.rows yview]
    button $card.next -image icon-list -compound left -command pick::Next
    button $card.copy -image icon-copy -compound left -text Copy -command pick::Copy
    foreach b {next copy} { ztk::class $card.$b add press }
    grid $card.title -row 0 -column 0 -sticky w -padx {20 0} -pady {14 0}
    grid $card.close -row 0 -column 1 -columnspan 2 -sticky ne -padx {4 8} -pady {8 0}
    grid $card.sub -row 1 -column 0 -columnspan 3 -sticky w -padx 20 -pady {0 8}
    grid $card.rows -row 2 -column 0 -columnspan 2 -sticky nsew -padx {20 8}
    grid columnconfigure $card 0 -weight 1
    grid rowconfigure $card 2 -weight 1
    frame $card.buttons
    ztk::class $card.buttons add clear
    grid $card.buttons -row 3 -column 0 -columnspan 3 -sticky ew -padx 20 -pady {10 16}
    grid columnconfigure $card.buttons {0 1} -weight 1 -uniform half
    grid propagate $card 0
}

# The bar is there only when the rows do not fit.
proc pick::Scrolled {bar first last} {
    # The text tells it one more time when the report goes.
    if {![winfo exists $bar]} return
    $bar set $first $last
    if {$first <= 0 && $last >= 1} { grid forget $bar } elseif {[winfo manager $bar] eq ""} {
        grid $bar -row 2 -column 2 -sticky ns -padx {0 8}
    }
}

proc pick::Fill {} {
    variable card
    variable things
    variable index
    variable fold
    set thing [lindex $things $index]
    set known [dict merge {title "" subtitle "" rows {} notes {} empty "" footnote "" source {}} $thing]
    $card.title configure -text [dict get $known title]
    $card.sub configure -text [dict get $known subtitle]
    if {[dict get $known subtitle] eq ""} { grid remove $card.sub } else { grid $card.sub }
    set t $card.rows
    $t configure -state normal
    $t delete 1.0 end
    foreach {part text} [Text $known] {
        if {[$t index end-1c] ne "1.0"} { $t insert end \n }
        $t insert end $text $part
    }
    if {[dict get $known source] ne ""} { Source $t [dict get $known source] }
    $t configure -state disabled
    $t tag configure label -font {Inter -14} -spacing1 8
    $t tag configure value -font {Inter -16 bold}
    $t tag configure note -font {Inter -16} -spacing1 8
    $t tag configure raw -font {Inter -14}
    # An open fold begins at the top, so a person sees its data at once.
    $t yview [expr {$fold ? "data" : "1.0"}]
    set more [expr {[llength $things] - 1}]
    $card.next configure -text "$more more here"
    if {$more} {
        grid $card.next -in $card.buttons -row 0 -column 0 -sticky ew -padx {0 6}
        grid $card.copy -in $card.buttons -row 0 -column 1 -sticky ew -padx {6 0}
    } else {
        grid forget $card.next
        grid $card.copy -in $card.buttons -row 0 -column 0 -columnspan 2 -sticky ew
    }
    raise $card.next
    raise $card.copy
}

# The parts of an object, as PART TEXT ...
proc pick::Text {thing} {
    set out {}
    foreach n [dict get $thing notes] { lappend out note $n }
    foreach r [dict get $thing rows] { lappend out label [dict get $r label] value [dict get $r value] }
    if {[dict get $thing empty] ne ""} { lappend out note "The chart has no more to say about it." }
    if {[dict get $thing footnote] ne ""} { lappend out note [dict get $thing footnote] }
    return $out
}

# The last line of the text is the button of the fold, and its data below it.
proc pick::Source {t source} {
    variable fold
    button $t.fold -text [expr {$fold ? "Hide the data of the chart" : "Data of the chart"}] -font {Inter -16 bold} -padx 16 -command pick::Fold
    ztk::class $t.fold add press
    $t insert end \n
    $t window create end -window $t.fold -pady 10
    $t mark set data "end -1 line linestart"
    $t mark gravity data left
    if {!$fold} return
    foreach r $source {
        # A part of another attribute stands below it, a step to the right.
        $t insert end "\n[string repeat "\u2003" [dict get $r depth]][dict get $r label]" raw
        if {[dict get $r value] ne ""} { $t insert end "  [dict get $r value]" raw }
    }
}

proc pick::Fold {} {
    variable fold
    set fold [expr {!$fold}]
    Fill
}

proc pick::Next {{step 1}} {
    variable things
    variable index
    variable fold 0
    set index [expr {($index + $step) % [llength $things]}]
    Fill
    screen::layout
}

proc pick::Copy {} {
    variable things
    variable index
    variable card
    variable place
    set thing [dict merge {title "" subtitle "" rows {} notes {} empty "" footnote ""} [lindex $things $index]]
    set lines [list [dict get $thing title]]
    if {[dict get $thing subtitle] ne ""} { lappend lines [dict get $thing subtitle] }
    lappend lines [::lookout::format position {*}$place]
    foreach n [dict get $thing notes] { lappend lines $n }
    foreach r [dict get $thing rows] { lappend lines "[dict get $r label]: [dict get $r value]" }
    clipboard clear
    clipboard append [join $lines \n]
    $card.copy configure -text Copied
    after 1500 [list pick::Copied $card.copy]
}
proc pick::Copied {b} { if {[winfo exists $b]} { $b configure -text Copy } }

proc pick::close {} {
    variable card
    variable turn
    variable symbol ""
    variable next
    incr turn
    after cancel $next
    if {![winfo exists $card]} return
    destroy $card .mark
    ::lookout::chart unpin report
    screen::layout
}
