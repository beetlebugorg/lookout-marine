# A plugin in Tcl with the real core: its rights, its limits, its panel, and a saved file.
#     test/core/boat.sh zig-out/bin/lookout test/core/tcl-plugin.tcl
set argv ""
set here [file dirname [file normalize [info script]]]
source [file join $here ../../app/main.tcl]
start::close
set guest::pauses {}
proc check {what script {ms 15000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {![uplevel #0 $script]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what: $::guest::stopped"; return }
        set ::tick 0; after 10 {set ::tick 1}; vwait ::tick
    }
    puts "ok $what"
}
set temp [file join [file dirname $::package::folder] try]
# Runs main.tcl TEXT with RIGHTS, and gives its ID
proc offer {name rights text} {
    set dir [file join $::temp $name]
    file mkdir $dir
    foreach {file data} [list manifest.json "{\"id\":\"org.example.$name\",\"name\":\"T $name\",\"version\":\"1.0.0\",\"api\":\"1.0.0\",\"rights\":\[[join [lmap r $rights { string cat \"$r\" }] ,]\],\"work\":true,\"panel\":{\"height\":120}}" main.tcl $text] {
        set f [open [file join $dir $file] w]; puts $f $data; close $f
    }
    lassign [package::read [file join $dir manifest.json]] plugin module
    set id org.example.$name
    foreach right $rights { guest::allow $id $right }
    package::Run [dict replace $plugin origin developer] $module
    return $id
}
proc why {id} { dict getdef $::guest::stopped $id "" }
check "a boat" {expr {[dict get [lookout::boat position] state] eq "live"}}
set id [offer loop {} {lookout::work {while 1 {}}}]; set t0 [clock milliseconds]
check "an endless loop ends" {expr {[why $id] ne ""}}
puts "   after [expr {[clock milliseconds] - $t0}] ms: [why $id]"
set id [offer hog {} {lookout::work {set x [string repeat a 1000000]; while 1 {append x $x}}}]
check "too much memory ends" {expr {[why $id] ne ""}}
puts "   [why $id]"
set id [offer deep {} {proc f {} {f}; lookout::work {catch f e; lookout::log "caught: $e"; lookout::status a running fine}}]
check "a deep recursion is an error of Tcl" {expr {[guest::Says $id] eq "fine"}}
set id [offer bad {} "lookout::work {\n    nonsense 1\n}"]
check "an error ends it" {expr {[why $id] ne ""}}
puts "   [why $id]"
foreach word {open socket exec file source load interp thread::create after\ 1 clock glob cd env} { lappend words $word }
set id [offer out {} [string map [list %W $words] {lookout::work {
    set have {}
    foreach w {%W} { if {[info commands [lindex $w 0]] ne "" && $w ne "after 1"} { lappend have $w } }
    lookout::status a running "have: $have, [llength [info commands]] commands"
    lookout::log [lsort [info commands]]
}}]]
check "no way out" {string match "have: ,*" [guest::Says $id]}
puts "   [guest::Says $id]"
set id [offer right {read-boat} {lookout::work {
    set r [catch {lookout::layer-text 1 2 hello boat} e]
    lookout::status a running "r=$r item=$e last=[lookout::last-error]"
}}]
check "a right that it does not have" {string match "*no right to draw*" [guest::Says $id]}
puts "   [guest::Says $id]"
set id [offer panel {panel} {lookout::panel {
    label .l -textvariable words; button .b -text "Press" -command {incr ::n; set ::words "pressed $::n"}
    pack .l .b -pady 4
    set words start; set n 0
}}]
guest::open $id
check "a panel" {expr {[dict exists $guest::running $id] && [catch {[dict get $guest::running $id] eval {winfo children .}} kids] == 0 && [llength $kids] == 2}}
set p [dict get $guest::running $id]
set b [lindex [$p eval {winfo children .}] 1]; set l [lindex [$p eval {winfo children .}] 0]
$p eval [list $b invoke]; $p eval [list $b invoke]
check "a press changes the text" {expr {[$p eval [list $l cget -text]] eq "pressed 2"}}
set loop [offer ploop {panel} {lookout::panel {while 1 {}}}]
guest::open $loop; set t0 [clock milliseconds]
check "an endless loop in a panel ends" {expr {[why $loop] ne ""}}
puts "   after [expr {[clock milliseconds] - $t0}] ms: [why $loop]"
set id [offer saved {} {lookout::work {lookout::status a running one}}]
check "the first text" {expr {[guest::Says $id] eq "one"}}
set m [file join $temp saved manifest.json]
dict set package::watched $id [list $m [package::Times $m]]; package::Look
set f [open [file join $temp saved main.tcl] w]; puts $f {lookout::work {lookout::status a running "the second one"}}; close $f
set t0 [clock milliseconds]
check "a saved file starts it again" {expr {[guest::Says $id] eq "the second one"}}
puts "   after [expr {[clock milliseconds] - $t0}] ms"
exit
