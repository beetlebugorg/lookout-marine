# The report: what the chart has at a place, in words.
#
#   pick::ask X Y        asks for the place at X Y of the chart, and shows it
#   pick::close
#   pick::shown          1 while the report is there
#
# A vessel or another symbol of a plugin comes before the objects of the chart.
# "Data of the chart" opens a fold with each attribute as the chart file has it. The
# up and down arrows go through the objects.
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
}

proc pick::shown {} { variable card; winfo exists $card }

proc pick::ask {x y} {
    variable turn
    variable touched
    incr turn
    set touched [list $x $y]
    ::lookout::pick symbol $x $y -command [list pick::Symbol $turn $x $y]
}

proc pick::Symbol {mine x y status value args} {
    variable turn
    if {$mine != $turn} return
    if {$status eq "ok" && $value ne ""} {
        # The same form as an object of the chart.
        set rows [lmap row [dict get $value rows] { list label [lindex $row 0] value [lindex $row 1] depth 0 file "" }]
        Show [list [dict create title [dict get $value title] rows $rows]] [dict get $value lon] [dict get $value lat]
        return
    }
    ::lookout::chart place $x $y -command [list pick::Place $mine]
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
    if {![winfo exists $card]} Make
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
    incr turn
    if {![winfo exists $card]} return
    destroy $card .mark
    ::lookout::chart unpin report
    screen::layout
}
