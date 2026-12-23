# Each line of the list of features has a test.
#
#   ztk --headless --allow file,channels features.tcl ?-list FEATURES.md? ?-tests DIR? ?-count?
#
# A line of the list is a row of a table whose first cell is an ID, such as
# chart.pan. A test of it is `test chart.pan-1 ...` in a file *.test of DIR. A line
# that a test with no screen cannot prove is in DIR/by-hand.txt: the ID, and the
# reason. The program fails for a line with no test and no reason, for a test or a
# reason with no line, and for an ID that is there two times. -count prints the
# numbers and does not fail for a line with no test, while the app is not done.

namespace eval features {}

proc features::read {file} {
    set f [open $file]
    fconfigure $f -encoding utf-8
    try { return [::read $f] } finally { close $f }
}

# The IDs of the list, in order. Doubles stay.
proc features::ids {text} {
    set out {}
    foreach line [split $text \n] {
        if {[regexp {^\s*\|\s*`?([a-z][a-z0-9-]*(?:\.[a-z0-9-]+)+)`?\s*\|} $line -> id]} { lappend out $id }
    }
    return $out
}

# The IDs that the text of a test file has a test for.
proc features::tested {text} {
    set out {}
    foreach line [split $text \n] {
        if {[regexp {^\s*test\s+([a-z][a-z0-9.-]*)-\d+\s} $line -> id] && $id ni $out} { lappend out $id }
    }
    return $out
}

# {ID REASON ...} of by-hand.txt. A reason can be empty.
proc features::byhand {text} {
    set out {}
    foreach line [split $text \n] {
        set line [string trim $line]
        if {$line eq "" || [string index $line 0] eq "#"} continue
        regexp {^(\S+)\s*(.*)$} $line -> id why
        lappend out $id $why
    }
    return $out
}

# features::compare IDS TESTED BYHAND: {COUNTS FAULTS MISSING}.
proc features::compare {ids tested byhand} {
    set faults {}
    set missing {}
    if {![llength $ids]} { lappend faults "the list has no line with an ID" }
    foreach id [lsort -unique $ids] {
        if {[llength [lsearch -all -exact $ids $id]] > 1} { lappend faults "$id is in the list two times" }
    }
    foreach id $ids { if {$id ni $tested && ![dict exists $byhand $id]} { lappend missing $id } }
    foreach id $tested { if {$id ni $ids} { lappend faults "a test for $id, which is not in the list" } }
    foreach {id why} $byhand {
        if {$id ni $ids} { lappend faults "by-hand.txt has $id, which is not in the list" }
        if {$why eq ""} { lappend faults "by-hand.txt has no reason for $id" }
        if {$id in $tested} { lappend faults "$id has a test and is in by-hand.txt" }
    }
    set n [llength $ids]
    list "$n features: [expr {$n - [llength $missing] - [dict size $byhand]}] with a test, [dict size $byhand] by hand, [llength $missing] with nothing" $faults $missing
}

proc features::main {argv} {
    set here [file dirname [file normalize [info script]]]
    set opts [dict create -list [file join [file dirname $here] features.md] -tests $here]
    set count 0
    while {[llength $argv]} {
        set argv [lassign $argv k]
        if {$k eq "-count"} { set count 1; continue }
        if {![dict exists $opts $k] || ![llength $argv]} { puts stderr "usage: features.tcl ?-list FEATURES.md? ?-tests DIR? ?-count?"; exit 2 }
        set argv [lassign $argv v]
        dict set opts $k $v
    }
    set tested {}
    foreach f [lsort [glob -nocomplain -directory [dict get $opts -tests] *.test]] { lappend tested {*}[tested [read $f]] }
    set hand [file join [dict get $opts -tests] by-hand.txt]
    set byhand [expr {[file exists $hand] ? [byhand [read $hand]] : {}}]
    lassign [compare [ids [read [dict get $opts -list]]] [lsort -unique $tested] $byhand] text faults missing
    puts $text
    foreach f $faults { puts stderr $f }
    if {!$count} { foreach id $missing { puts stderr "$id has no test" } }
    exit [expr {[llength $faults] || (!$count && [llength $missing])}]
}

if {[info exists argv0] && [file tail $argv0] eq "features.tcl"} { features::main $argv }
