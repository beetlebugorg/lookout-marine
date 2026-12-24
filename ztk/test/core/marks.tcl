# test/core/marks.sh starts this, with the step and a chart.
lassign $argv step path
set argv [list $path]
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
proc check {what condition} {
    set end [expr {[clock milliseconds] + 20000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $::step $what: [marks], [lookout::chart state], [lookout::chart pins]"; exit 1 }
        wait 20
    }
    puts "ok $what"
}
proc wait {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { set ::tick 0; after 10 {set ::tick 1}; vwait ::tick } }
proc got {status value args} { set ::answer [list $status $value] }
proc ask {args} { set ::answer ""; {*}$args -command got; while {$::answer eq ""} { wait 5 }; lindex $::answer 1 }
proc marks {} { lmap m [ask lookout::marker list] { dict get $m name } }
# The menu at a point of the chart, and one entry of it
proc choose {x y pattern} {
    destroy .chart.menu
    chart::menu $x $y
    check "a menu with \"$pattern\"" "\[winfo exists .chart.menu] && \[catch {.chart.menu index [list $pattern]}] == 0"
    .chart.menu unpost
    .chart.menu invoke $pattern
}
start::close
check "the chart is open" {[lookout::chart state] eq "open" && ![lookout::chart building]}
set w [expr {[winfo width .chart] / 2}]
set h [expr {[winfo height .chart] / 2}]
switch $step {
    drop {
        #: test marker.drop-2 {the core has one marker more at that place, and it is there after a restart}
        check "no marks at the start" {[marks] eq ""}
        set place [ask lookout::chart place [expr {$w - 200}] [expr {$h - 100}]]
        choose [expr {$w - 200}] [expr {$h - 100}] "Drop a marker"
        check "one marker, and it has a name" {[marks] eq "{Mark 1}"}
        set m [lindex [ask lookout::marker list] 0]
        check "it is at the place of the press" {abs([dict get $m lon] - [lindex $place 0]) < 1e-9 && abs([dict get $m lat] - [lindex $place 1]) < 1e-9}
        choose [expr {$w + 200}] [expr {$h + 100}] "Drop a marker"
        check "a second one has another name" {[marks] eq "{Mark 1} {Mark 2}"}
        #: test menu.copy-position-2 {the core reads the text of the clipboard back}
        choose $w $h Copy*
        set at [ask lookout::chart place $w $h]
        set back [lookout::parse position [clipboard get]]
        # Three digits of a minute are less than 2 metres.
        check "the core reads the copied position back" {abs([lindex $back 0] - [lindex $at 0]) < 1.7e-5 && abs([lindex $back 1] - [lindex $at 1]) < 1.7e-5}
    }
    rename {
        #: test marker.rename-4 {a new name is there after a restart}
        check "both are back" {[marks] eq "{Mark 1} {Mark 2}"}
        set m [lindex [ask lookout::marker list] 0]
        lookout::chart pin mark [dict get $m lon] [dict get $m lat]
        check "the first is on the screen" {[dict exists [lookout::chart pins] mark]}
        choose {*}[lmap v [dict get [lookout::chart pins] mark] { expr {round($v)} }] "Rename*Mark 1*"
        check "the panel has the old name" {[winfo exists .goto] && $goto::text eq "Mark 1"}
        set goto::text "Göteborg ⚓ 1"
        goto::Go
        check "it has the new name" {[lindex [marks] 0] eq "Göteborg ⚓ 1"}
    }
    remove {
        #: test marker.remove-3 {it is gone, also after a restart}
        check "the new name is back" {[marks] eq "{Göteborg ⚓ 1} {Mark 2}"}
        set m [lindex [ask lookout::marker list] 0]
        lookout::chart pin mark [dict get $m lon] [dict get $m lat]
        check "it is on the screen" {[dict exists [lookout::chart pins] mark]}
        choose {*}[lmap v [dict get [lookout::chart pins] mark] { expr {round($v)} }] "Remove*"
        check "one is left" {[marks] eq "{Mark 2}"}
    }
    none {
        check "the other one is back" {[marks] eq "{Mark 2}"}
        #: test pick.open-11 {the report on a light has the title and the rows of the core}
        proc light {} {
            for {set x 40} {$x < 2 * $::w} {incr x 24} {
                for {set y 40} {$y < 2 * $::h} {incr y 24} {
                    set all [ask lookout::pick at {*}[ask lookout::chart place $x $y]]
                    if {$all ne "" && [dict get [lindex $all 0] class] eq "LIGHTS"} { return [list $x $y [lindex $all 0]] }
                }
            }
            puts "FAILED: the chart shows no light"; exit 1
        }
        lassign [light] x y thing
        choose $x $y "What is here?"
        check "the report is open" {[pick::shown]}
        check "its title is that of the core" {[.report.title cget -text] eq [dict get $thing title] && [dict get $thing title] ne ""}
        set text [.report.rows get 1.0 end]
        check "it has each row of the core" {[llength [dict get $thing rows]] > 0 && [llength [lmap r [dict get $thing rows] { if {[string first [dict get $r value] $text] >= 0} continue; set r }]] == 0}
        #: test pick.source-2 {the fold has each attribute of the object}
        pick::Fold
        set text [.report.rows get 1.0 end]
        check "the fold has each attribute" {[llength [dict get $thing source]] > 2 && [llength [lmap r [dict get $thing source] { if {[string first "[dict get $r label]  [dict get $r value]" $text] >= 0} continue; set r }]] == 0}
        pick::close
        # A place where the chart has a note for the person
        proc noted {} {
            for {set x 40} {$x < 2 * $::w} {incr x 24} {
                for {set y 40} {$y < 2 * $::h} {incr y 24} {
                    foreach f [ask lookout::pick at {*}[ask lookout::chart place $x $y]] { if {[dict get $f notes] ne ""} { return $f } }
                }
            }
        }
        set f [noted]
        puts "   notes: [expr {$f eq "" ? "none on this chart" : [dict get $f notes]}]"
    }
}
exit
