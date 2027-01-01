# The plugins of the guide with the real core. First the two of "Build your first plugin", and no
# instruments: the test boat gives the position, and the ring is around it.
#     zig-out/bin/lookout test/core/guide-plugins.tcl
set argv ""
set here [file dirname [file normalize [info script]]]
source [file join $here ../../app/main.tcl]
start::close
# A plugin with a fault does not start again, so the fault shows.
set guest::pauses {}
set failed 0
proc check {what script {ms 15000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {![uplevel #0 $script]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what: $::guest::stopped"; set ::failed 1; return }
        set ::tick 0; after 10 {set ::tick 1}; vwait ::tick
    }
    puts "ok $what"
}
# With no window an `after` of the app can end early, so this looks at the clock.
proc pause {ms} {
    set end [expr {[clock milliseconds] + $ms}]
    while {[clock milliseconds] < $end} { set ::tick 0; after 10 {set ::tick 1}; vwait ::tick }
}
set drawn {}
trace add execution guest::Drawn enter {apply {{cmd args} { dict set ::drawn [lindex $cmd 1] $cmd }}}
# As a person does: the file opens, and "Install" says yes to all rights.
proc install {name} {
    set path [file join $::here ../../plugins/tcl $name manifest.json]
    package::offer $path
    package::install $path
}
check "no position at the start" {expr {[dict get [lookout::boat position] state] ne "live"}}
install ring
check "the ring runs" {dict exists $guest::works org.example.ring}
pause 1000
check "no ring with no position" {expr {![dict exists $drawn org.example.ring]}}
install test-boat
check "the boat has a position" {expr {[dict get [lookout::boat position] state] eq "live"}}
puts "   [lookout::boat position]"
check "the ring is there" {dict exists $drawn org.example.ring}
puts "   [string range [dict getdef $drawn org.example.ring {}] 0 160]"
set was [dict getdef $drawn org.example.ring {}]
check "it moves with the boat" {expr {[dict get $drawn org.example.ring] ne $was}}
guest::open org.example.ring
# One mile with 5 knots
check "the panel says 12 minutes" {expr {[dict exists $guest::running org.example.ring] && ![catch {[dict get $guest::running org.example.ring] eval {[winfo children .] cget -text}} said] && $said eq "The ring is 12 minutes away."}}
puts "   $said"

# ---- Each listing of the other pages: a plugin of its own, with all rights
package::Look
foreach id {org.example.ring org.example.test-boat} { package::End $id }
proc text {path} { set f [open $path]; fconfigure $f -encoding utf-8; set t [read $f]; close $f; return $t }
set guide [file join $here ../../../docs/docs/developer-guide/plugins]
proc listings {page kind} { lmap {- code} [regexp -all -inline "```$kind\n(.*?)```" [text [file join $::guide $page]]] { set code } }
set temp [file join [file dirname $package::folder] try]
proc offer {name code {more {[]}}} {
    set dir [file join $::temp $name]
    file mkdir $dir
    set f [open [file join $dir manifest.json] w]
    puts $f "{\"id\":\"org.example.$name\",\"name\":\"T $name\",\"version\":\"1.0.0\",\"api\":\"1.0.0\",\"rights\":\[\"read-boat\",\"write-boat\",\"read-ships\",\"draw\",\"alarm\",\"store\",\"panel\"\],\"work\":true,\"panel\":{\"height\":120},\"settings\":$more}"
    close $f
    set f [open [file join $dir main.tcl] w]; fconfigure $f -encoding utf-8; puts $f $code; close $f
    package::offer [file join $dir manifest.json]
    package::install [file join $dir manifest.json]
    return org.example.$name
}
set settings [lindex [regexp -inline {"settings": (\[.*\])\n\}} [lindex [listings settings.md json] 0]] 1]
# The list of places stands in a listing of its own.
set places [lindex [regexp -inline {"settings": (\[.*\])\n\}} [lindex [listings settings.md json] 1]] 1]
# What the panel of ID shows, or a script in it
proc panel {id script} { expr {[dict exists $guest::running $id] && ![catch {[dict get $guest::running $id] eval $script} r] ? $r : ""} }
# The values of the boat for the listings. The wind changes, so what watches it runs.
offer supply {package require lookout
set wind 8.0
lookout::work { lookout::timer 0.3 1 say; say }
proc say {} { set ::wind [expr {17.0 - $::wind}]; lookout::publish main {electrical.batteries.house.voltage environment.wind.speedTrue environment.wind.directionTrue} [list 11.8 $::wind 90] 0 }}
check "the values for the listings are there" {expr {[dict getdef [lindex [lookout::boat value electrical.batteries.house.voltage] 0] state ""] eq "live"}}
set n 0
foreach page {events.md chart.md panels.md settings.md} {
    set k -1
    foreach code [listings $page tcl] {
        set name [file rootname $page]-[incr k]
        # The last words come only when all before them ran.
        set id [offer $name "$code\nlookout::work { lookout::status main running {to the end} }" [expr {$name eq "settings-1" ? $places : $settings}]]
        if {[string match *lookout::panel* $code]} { guest::open $id; check "the panel of $name" {dict exists $guest::running $::id} }
        check "$name runs to its end" {expr {[guest::Says $::id] eq "to the end"}} 6000
        pause 1000
        check "$name has no fault" {expr {![dict exists $guest::stopped $::id]}} 1
        incr n
        switch -- $name {
            events-2 { check "the work part answers the panel" {expr {[panel $::id {[winfo children .] cget -text}] eq "The work part runs."}} }
            chart-0 { check "the line is there" {dict exists $drawn $::id} }
            chart-1 { check "the alarm of the battery" {dict exists $guest::alarms $::id low} }
            settings-1 {
                check "no place at the start" {expr {![string match *Reef* [dict getdef $drawn $::id ""]]}} 1
                guest::Choose $id places {{id a name Reef lat 38.97 lon -76.45} {id b name Wreck lat 38.98 lon -76.46}}
                check "each place is on the chart" {string match *Reef*Wreck* [dict getdef $drawn $::id ""]}
            }
            panels-0 {
                panel $id {[lindex [winfo children .] 1] invoke}
                check "a press counts" {expr {[panel $::id {[lindex [winfo children .] 0] cget -text}] eq "1 times"}}
            }
        }
        package::End $id
    }
}
check "all listings ran" [list expr "$n == 9"] 1
# The guide promises that the page of a plugin says to its author why it stopped.
set id [offer wrong "lookout::work { error {wrong on purpose} }"]
guest::open $id
proc words {w} { set all [expr {[winfo class $w] eq "Label" ? [list [$w cget -text]] : ""}]; foreach c [winfo children $w] { lappend all {*}[words $c] }; return $all }
check "the page says why it stopped" {expr {[lsearch -glob [words .] "*wrong on purpose*"] >= 0}} 6000
# A saved file starts the plugin again, and the chart says how that went.
foreach {code says} {{error {wrong once more}} "T wrong had a fault*" {lookout::status main running good} "T wrong started again"} {
    set f [open [file join [file dirname [lindex [dict get $package::watched $id] 0]] main.tcl] w]
    puts $f "package require lookout\nlookout::work { $code }"; close $f
    pause 2500
    check "a saved file: $says" {expr {[winfo exists .note.text] && [string match $says [.note.text cget -text]]}} 6000
}
# Each command of the reference is there.
set names [lsort -unique [lmap {- w} [regexp -all -inline -line {^(lookout::[\w-]+)} [text [file join $guide reference.md]]] { set w }]]
set id [offer names "lookout::work { lookout::status main running \"missing:\[lmap w {$names} { if {\[info commands \$w\] ne {}} continue; set w }\]\" }" ]
check "each command of the reference" {expr {[guest::Says $::id] eq "missing:"}}
puts "   [llength $names] commands, [guest::Says $id]"
exit $failed
