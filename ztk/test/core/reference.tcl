# Runs each example of the pages about the commands, and compares the answers:
#
#     test/core/reference.sh zig-out/bin/lookout US5MD1MC.000
#
# The chart is the harbor of Annapolis, from NOAA. It can be a prepared one, a
# .pmtiles. An example is a block
# of `tcl` with lines that start with "% ". The lines after it are the answer.
#   ...        in an answer stands for any text
#   3.09       is a number of the app that rounds to it
# The answer of a question comes through `answer`, as on the pages.

lassign $argv pages chart
pack [lookout::view .c -width 800 -height 600]
wm geometry . 800x600

set said {}
proc answer {args} { lappend ::said {*}$args }
# By the real clock: with no screen, `after` alone jumps over the time.
proc wait {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { after 5 {set ::tick 1}; vwait ::tick } }
proc until {script {ms 60000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {[clock milliseconds] < $end} {
        if {[uplevel #0 [list expr $script]]} { return 1 }
        wait 50
    }
    return 0
}

# One word of the page against one word of the app. The page rounds a number.
proc same {want got} {
    if {[regexp {^-?\d+\.(\d+)$} $want - part] && [string is double -strict $got]} {
        return [expr {[format %.[string length $part]f $got] == $want}]
    }
    string equal $want $got
}
proc words {text} { regexp -all -inline {\S+} [string map {\{ " \{ " \} " \} "} $text] }
proc like {want got} {
    if {$want eq {}} { return [expr {$got eq {}}] }
    set rest [lassign $want w]
    if {$w eq "..."} {
        for {set i 0} {$i <= [llength $got]} {incr i} { if {[like $rest [lrange $got $i end]]} { return 1 } }
        return 0
    }
    expr {$got ne {} && [same $w [lindex $got 0]] && [like $rest [lrange $got 1 end]]}
}

set bad 0
set count 0
proc check {page command want} {
    incr ::count
    set ::said {}
    if {[catch {uplevel #0 $command} got o]} {
        append got "\n" [dict get $o -errorcode]
    } elseif {[string match "*-command answer*" $command]} {
        until {$::said ne ""}
        set got $::said
    } else {
        # The chart does an action some frames later, and a slow computer takes
        # longer for the new picture.
        wait 700
        until {![lookout::chart building]}
    }
    if {![like [words $want] [words $got]]} {
        incr ::bad
        puts "FAIL $page: $command\n  page: $want\n  app:  $got"
    }
}

# Each verb of src/areas has its row in a table "Verb of `lookout::AREA`", and each
# row has its verb.
proc slurp {path} { set f [open $path]; fconfigure $f -encoding utf-8; set text [read $f]; close $f; return $text }
set verbs {}
foreach file [glob [file join [file dirname [info script]] ../../src/areas *.zig]] {
    foreach {all area body} [regexp -all -inline {command\.area\("(\w+)", \.\{([^\}]*)\}} [slurp $file]] {
        foreach {all verb} [regexp -all -inline {\.(?:@")?(\w+)"? =} $body] { lappend verbs "$area $verb" }
    }
}
set rows {}
foreach page [glob -directory $pages *.md] {
    set area ""
    foreach line [split [slurp $page] \n] {
        if {[string index $line 0] ne "|"} { set area ""; continue }
        if {[regexp {^\| Verb of `lookout::(\w+)`} $line - area] || $area eq ""} { continue }
        foreach {all verb} [regexp -all -inline {`(\w+)[^`]*`} [lindex [split $line |] 1]] { lappend rows "$area $verb" }
    }
}
foreach v [lsort -unique $verbs] { incr count; if {$v ni $rows} { incr bad; puts "FAIL no page has lookout::$v" } }
foreach r [lsort -unique $rows] { incr count; if {$r ni $verbs} { incr bad; puts "FAIL lookout::$r is on a page and not in the program" } }

until {[lookout::chart state] ne "opening"}
# A chart of NOAA becomes a prepared one first, as when a person adds it.
if {[file extension $chart] eq ".000"} {
    until {![catch {lookout::library list}]}
    lookout::library prepare $chart
    until {[dict get [lookout::library progress] state] in {done failed stopped}} 300000
    until {[lookout::library charts] ne ""}
    # The pages begin with an empty library, and `remove` deletes what was prepared.
    set made [lindex [lookout::library charts] 0]
    # DATA/charts/SET/CHART/CHART.pmtiles, and `remove` deletes SET.
    set copy [file join [file dirname [file dirname [file dirname [file dirname $made]]]] [file tail $made]]
    file copy $made $copy
    lookout::library remove $chart
    until {[lookout::library list] eq ""}
    set chart $copy
}
foreach page [lsort [glob -directory $pages *.md]] {
    set name [file tail $page]
    set text [slurp $page]
    # Each page starts with the same chart in the same place.
    lookout::chart open [list $chart]
    if {![until {[lookout::chart state] eq "open" && ![lookout::chart building]}]} {
        puts "FAIL $name: the chart did not open: [lookout::chart state]"
        exit 1
    }
    lookout::chart glide 0
    lookout::chart go -76.47 38.97 -scale 25000
    wait 1500
    foreach {all block} [regexp -all -inline {```tcl\n(.*?)```} $text] {
        set command ""; set want ""
        foreach line [split $block \n] {
            if {[string match "% *" $line]} {
                if {$command ne ""} { check $name $command [string trim $want] }
                set command [string range $line 2 end]; set want ""
            } elseif {$command ne "" && ![info complete $command]} {
                append command \n $line
            } else {
                append want $line \n
            }
        }
        if {$command ne ""} { check $name $command [string trim $want] }
    }
}
puts "$count checks, $bad wrong"
exit [expr {$bad > 0 || $count == 0}]
