# How many features of the list work in the new app, and which have no test.
#
#   ztk --headless --allow file,channels features.tcl ?-list FEATURES.md? ?-tests DIR? ?-count | -each?
#
# A line of the list is a row of a table whose first cell is an ID, such as
# `chart.pan`. A line that works has the mark ✓ after its ID. A test of it is
# `test chart.pan-1 ...` in a file *.test of DIR (app/), or a script for the real
# core in core/ that has the comment `#: test chart.pan-9 {what it sees}` at its
# check. A line that a test with
# no screen cannot prove is in DIR/by-hand.txt: the ID, and the reason.
#
# -count prints one line, such as "22 of 133". A mark counts only when the line
# has a test or a reason. -each prints one line for each feature, such as
# "chart.pan works, with the tests chart.pan-1 chart.pan-2", "pick.keys works in
# part, with the test pick.keys-1", or "chart.fit is missing", and then the count.
# With neither of the two, the program names each line that has no mark or no
# test, and it fails while there is one.
#
# All of them fail for a mark, a test, or a reason that is wrong: a mark with no
# test, a test or a reason with no line, and an ID that is there two times.

namespace eval features {}

proc features::read {file} {
    set f [open $file]
    fconfigure $f -encoding utf-8
    try { return [::read $f] } finally { close $f }
}

# {ID MARKED ...} of the list, in order. Doubles stay.
proc features::lines {text} {
    set out {}
    foreach line [split $text \n] {
        if {[regexp {^\s*\|\s*`?([a-z][a-z0-9-]*(?:\.[a-z0-9-]+)+)`?\s*(\u2713?)\s*\|} $line -> id mark]} { lappend out $id [expr {$mark ne ""}] }
    }
    return $out
}

# {ID {TEST ...} ...}: the tests in the text of the test files, for each ID.
proc features::tests {text} {
    set out {}
    foreach line [split $text \n] {
        if {[regexp {^\s*(?:#:\s*)?test\s+(([a-z][a-z0-9.-]*)-\d+)\s} $line -> name id]} {
            if {![dict exists $out $id] || $name ni [dict get $out $id]} { dict lappend out $id $name }
        }
    }
    return $out
}

# What to say about each line of the list.
proc features::each {lines tests byhand} {
    lmap {id mark} $lines {
        if {[dict exists $tests $id]} {
            set names [dict get $tests $id]
            set by "with the test[expr {[llength $names] > 1 ? {s} : {}}] [join $names]"
        } elseif {[dict exists $byhand $id]} { set by "by hand: [dict get $byhand $id]" } else { set by "" }
        if {$by eq ""} { string cat "$id is missing" } elseif {$mark} { string cat "$id works, $by" } else { string cat "$id works in part, $by" }
    }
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

# features::compare LINES TESTED BYHAND: {WORKING ALL FAULTS UNTESTED UNMARKED}.
# UNMARKED has the lines with a test and no mark.
proc features::compare {lines tested byhand} {
    set faults {}
    set untested {}
    set unmarked {}
    set works 0
    set ids [lmap {id mark} $lines { set id }]
    if {![llength $ids]} { lappend faults "the list has no line with an ID" }
    foreach id [lsort -unique $ids] {
        if {[llength [lsearch -all -exact $ids $id]] > 1} { lappend faults "$id is in the list two times" }
    }
    foreach {id mark} $lines {
        if {$id in $tested || [dict exists $byhand $id]} {
            if {$mark} { incr works } else { lappend unmarked $id }
        } else {
            lappend untested $id
            if {$mark} { lappend faults "$id has the mark and no test" }
        }
    }
    foreach id $tested { if {$id ni $ids} { lappend faults "a test for $id, which is not in the list" } }
    foreach {id why} $byhand {
        if {$id ni $ids} { lappend faults "by-hand.txt has $id, which is not in the list" }
        if {$why eq ""} { lappend faults "by-hand.txt has no reason for $id" }
        if {$id in $tested} { lappend faults "$id has a test and is in by-hand.txt" }
    }
    list $works [llength $ids] $faults $untested $unmarked
}

proc features::main {argv} {
    set here [file dirname [file normalize [info script]]]
    set opts [dict create -list [file join [file dirname $here] features.md] -tests [file join $here app]]
    set count 0
    set each 0
    while {[llength $argv]} {
        set argv [lassign $argv k]
        if {$k eq "-count"} { set count 1; continue }
        if {$k eq "-each"} { set each 1; continue }
        if {![dict exists $opts $k] || ![llength $argv]} { puts stderr "usage: features.tcl ?-list FEATURES.md? ?-tests DIR? ?-count | -each?"; exit 2 }
        set argv [lassign $argv v]
        dict set opts $k $v
    }
    set text ""
    foreach f [lsort [glob -nocomplain -directory [dict get $opts -tests] *.test]] { append text [read $f] \n }
    # Of a script for the real core only these comments count, not its commands.
    foreach f [lsort [glob -nocomplain -directory [file join [file dirname [dict get $opts -tests]] core] *.tcl]] {
        append text [join [lsearch -all -inline -regexp [split [read $f] \n] {^\s*#:\s*test\s}] \n] \n
    }
    set tests [tests $text]
    set hand [file join [dict get $opts -tests] by-hand.txt]
    set byhand [expr {[file exists $hand] ? [byhand [read $hand]] : {}}]
    set lines [lines [read [dict get $opts -list]]]
    if {$each} { puts [join [each $lines $tests $byhand] \n] }
    lassign [compare $lines [dict keys $tests] $byhand] works all faults untested unmarked
    puts "$works of $all"
    foreach f $faults { puts stderr $f }
    if {!$count && !$each} {
        puts "[llength $unmarked] with a test and no mark, [llength $untested] with no test"
        foreach id $unmarked { puts stderr "$id has a test and no mark" }
        foreach id $untested { puts stderr "$id has no test" }
    }
    exit [expr {[llength $faults] || (!$count && !$each && $works < $all)}]
}

if {[info exists argv0] && [file tail $argv0] eq "features.tcl"} { features::main $argv }
