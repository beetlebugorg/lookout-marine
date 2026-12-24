# test/core/depths.sh runs this.
#: test setup.depths-6 {the real core gives the depths of a boat, and the next start has them}
lassign $argv step picture
set argv ""
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
proc check {what condition} {
    set end [expr {[clock milliseconds] + 15000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what: [::lookout::mariner get]"; exit 1 }
        set ::tick 0; after 5 {set ::tick 1}; vwait ::tick
    }
    puts "ok $what"
}
proc depths_of {} { lmap n {safety-depth shallow-contour safety-contour deep-contour} { expr {round([settings::get $n] * 1000) / 1000.0} } }
splash::done
start::close
page::open Boat
check "the page is there ($step)" {[depths::Field] ne "none"}
if {$step eq "first"} {
    check "it begins with no boat" {[[depths::Field] get] eq "" && [::lookout::mariner boat] eq ""}
    set before [depths_of]
    focus -force [depths::Field]
    update
    [depths::Field] delete 0 end
    [depths::Field] insert end 1.8
    check "the chart waits for the end of the typing" {[depths_of] eq $before}
    event generate [depths::Field] <Return>
    check "1.8 m and 0.6 m need 3 m, with the lines at 5 m and 10 m" {[depths_of] eq {3.0 3.0 5.0 10.0}}
    set p [depths::Plan]
    check "the picture has four lines and twelve numbers, and those up to 3 m are bold" {
        [llength [dict get $p lines]] == 4 && [llength [dict get $p spots]] == 12 &&
        [lsearch -not [lmap s [dict get $p spots] { lassign $s x y n bold; expr {$bold == ($n <= 3)} }] 1] < 0}
    depths::Measure feet
    check "in feet it is 8 ft, 12 ft, and 30 ft" {[lmap n {safety-depth safety-contour deep-contour} { settings::Depth [settings::get $n] }] eq {{8 ft} {12 ft} {30 ft}}}
    depths::Measure meters
    check "and in meters the depths of before" {[depths_of] eq {3.0 3.0 5.0 10.0}}
} else {
    check "the boat is there again" {[[depths::Field] get] eq "1.8" && [::lookout::mariner boat] eq {1.8 0.6}}
    check "the depths are there again" {[depths_of] eq {3.0 3.0 5.0 10.0} && [depths::Is [depths::Plan]]}
}
if {$picture ne ""} {
    update
    set f [open $picture-$step.png wb]
    puts -nonewline $f [binary decode base64 [ztk::snapshot .]]
    close $f
}
# The chart thread writes the file.
set end [expr {[clock milliseconds] + 500}]
while {[clock milliseconds] < $end} { set ::tick 0; after 5 {set ::tick 1}; vwait ::tick }
exit
