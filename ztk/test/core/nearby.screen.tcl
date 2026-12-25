# The search on the network with the real core and the Avahi of the system:
#     NEARBY=1 test/core/signalk.sh zig-out/bin/lookout test/core/nearby.screen.tcl
lassign $argv step number
set argv ""
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
proc check {what condition} {
    set end [expr {[clock milliseconds] + 20000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what: $::nearby::found $::nearby::why\n[dict get [plugin::Find $::id] items]"; exit 1 }
        set ::tick 0; after 5 {set ::tick 1}; vwait ::tick
    }
    puts "ok $what"
}
set id org.beetlebug.signalk
proc one {} { lindex [dict values $::nearby::found] 0 }
start::close
page::open "Boat data"
check "the server says that it is there" {[one] ne "" && [dict get [one] host] ne ""}
puts "   [one]"
check "with its port" {[dict get [one] port] == $number}
nearby::Add $id servers [one]
check "it is in the list" {[llength [dict get [plugin::Setting $id servers] value]] == 1}
check "the plugin connects by the name" {[lsearch -glob [dict get [plugin::Find $id] items] "*connected*"] >= 0 && [string match "*state connected*" [dict get [plugin::Find $id] items]]}
page::close
check "the search ends with the page" {$::nearby::search eq "" && $::nearby::asks eq ""}
exit
