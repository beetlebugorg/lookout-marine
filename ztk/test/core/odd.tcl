# The odd values of plugins/PLUGIN/odd.tcl, and what the bar shows. odd.sh starts it.
lassign $argv kind port sending
set argv ""
set here [file dirname [file normalize [info script]]]
set faults 0
proc bgerror {text} { puts "FAILED with an error: $text"; incr ::faults }
source [file join $here ../../app/main.tcl]

proc nap {ms} {
    # Real time: with no display the clock of ztk does not run.
    set end [expr {[clock milliseconds] + $ms}]
    while {[clock milliseconds] < $end} { set ::tick 0; after 10 {set ::tick 1}; vwait ::tick }
}
proc give {text} {
    set f [open $::sending.new w]
    fconfigure $f -encoding utf-8
    puts -nonewline $f $text
    close $f
    file rename -force $::sending.new $::sending
}
proc bar {} {
    # The text of the core, when the two lines in the bar are that text
    set place [string map {\n " " "  " " "} [.bar.numbers.fix.text cget -text]]
    set text [hud::written]
    if {$text ne "" && [.bar.numbers.fix.text cget -text] eq [hud::Table $text]} { set place $text }
    set out [dict create place [expr {[string match "No position*" $place] ? "none" : $place}]]
    foreach id {speed course depth} {
        set f .bar.numbers.$id
        dict set out $id "[$f.value cget -text][expr {[winfo ismapped $f.age] ? " old" : ""}]"
    }
    # An alarm that is over is still in the list while nobody has answered it.
    dict set out alarm [lmap a [::lookout::alert list] { if {[dict getdef $a ended 0]} continue; string cat [dict get $a title] ". " [dict get $a body] }]
    return $out
}
proc check {name want} {
    set got [bar]
    set wrong {}
    dict for {part text} $want { if {[dict get $got $part] ne $text} { lappend wrong "$part is \"[dict get $got $part]\" and not \"$text\"" } }
    if {$wrong eq ""} { puts "ok $name" } else { puts "FAILED $name: [join $wrong {, }]"; incr ::faults }
}
proc good {sends shows} {
    set ::sends $sends
    set ::shows [set shows [dict merge $shows {alarm {}}]]
    give $sends
    set end [expr {[clock milliseconds] + 15000}]
    while {[dict remove [bar] alarm] ne $shows && [clock milliseconds] < $end} { nap 100 }
    check "a good source" $shows
}
proc case {name sends shows} {
    give $::sends
    nap 1500
    if {$::kind eq "signalk"} { set sends [expr {$sends eq "-" ? "" : [dict merge $::sends $sends]}] }
    give $sends
    nap 6500
    check $name [dict merge $::shows $shows]
}

start::close
nap 1000
if {$kind eq "signalk"} {
    lookout::plugin config org.beetlebug.signalk [list servers [list [list id local name Test host localhost port $port websocket 1 enabled 1]]] -command list
}
set f [open [file join $here ../../../plugins $kind odd.tcl]]
fconfigure $f -encoding utf-8
eval [read $f][close $f]
puts [expr {$faults ? "FAILED $faults" : "ok all"}]
exit [expr {$faults > 0}]
