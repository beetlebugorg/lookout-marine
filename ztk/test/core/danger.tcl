# One danger for the boat, and the alarm that must come. danger.sh starts it.
lassign $argv chart sending case
set argv ""
set faults 0
proc bgerror {text} { puts "FAILED with an error: $text"; incr ::faults }
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]

proc nap {ms} {
    # Real time: with no display the clock of ztk does not run.
    set end [expr {[clock milliseconds] + $ms}]
    while {[clock milliseconds] < $end} { set ::tick 0; after 10 {set ::tick 1}; vwait ::tick }
}
proc check {what condition} {
    if {[uplevel #0 [list expr $condition]]} { puts "ok $::case: $what" } else { puts "FAILED $::case: $what: [lookout::alert list]"; incr ::faults }
}
proc alarm {title} {
    foreach a [lookout::alert list] { if {[dict get $a title] eq $title && ![dict getdef $a ended 0]} { return $a } }
}
# The boat goes north at 6 knots until the condition is true, and for SECONDS at most.
set speed 3.09
set depth 6.0
proc sail {seconds condition} {
    set end [expr {[clock milliseconds] + $seconds * 1000}]
    while {[clock milliseconds] < $end && ![uplevel #0 [list expr $condition]]} {
        set ::lat [expr {$::lat + $::speed * 0.5 / 111320}]
        set f [open $::sending.new w]
        puts -nonewline $f [list [format "GPRMC,@T,A,38%07.4f,N,076%07.4f,W,6.0,0.0,@D,,,A" [expr {($::lat - 38) * 60}] [expr {(-$::lon - 76) * 60}]] "SDDPT,$::depth,0.0"]
        close $f
        file rename -force $::sending.new $::sending
        nap 500
    }
}
# Each tone of the alarm goes through here.
set tones 0
trace add execution siren::Strike enter {apply {args { incr ::tones }}}

# Dangers with no depth in the chart, and deep water south of each. A shoal lies before the
# rock, so its alarm comes first, and the one of the rock only after it. The last one is only
# the place where the boat sails while the sounder gives too little.
set places {
    wreck       {-76.4454258 38.973707  "Wreck ahead"}
    rock        {-76.4542978 38.9808106 "Rock ahead"}
    obstruction {-76.455415  38.9737903 "Obstruction ahead"}
    sounder     {-76.42963   38.9700    "Shallow water"}
}
lassign [dict get $places $case] lon to title
start::close
lookout::chart open [list $chart]
lookout::mariner boat 1.8 0.6
lookout::mariner set safety-contour 1.8
set lat [expr {$to - 400 / 111320.}]
sail 20 {[lookout::chart state] eq "open"}
sail 15 0
check "nothing sounds in deep water" {$tones == 0 && [alarm $title] eq ""}
if {$case eq "sounder"} {
    set depth 2.0
    set begin [clock milliseconds]
    sail 20 {[alarm $title] ne ""}
    puts "measured $case: [format %.1f [expr {([clock milliseconds] - $begin) / 1000.}]] s after the first shallow depth"
} else {
    sail 170 {[alarm $title] ne "" || $lat > $to}
    puts "measured $case: [expr {round(($to - $lat) * 111320 / $speed)}] s before it"
}
puts "   [alarm $title]"
check "the alarm comes" {[alarm $title] ne "" && [dict get [alarm $title] severity] eq "alarm"}
nap 600
check "a person sees it, and the tone sounds" {[winfo exists .alert] && [winfo ismapped .alert] && $tones > 0}
exit [expr {$faults > 0}]
