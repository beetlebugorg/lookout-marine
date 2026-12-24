# The pages of a plugin of somebody else, with the real core and a real module.
# test/core/plugins.sh starts it, after plugins.tcl, with the same files.
lassign $argv step folder
set argv ""
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
proc find {text {w .page}} {
    if {![winfo exists $w]} return
    if {[winfo class $w] eq "Button" && [winfo ismapped $w] && $text in [list [$w cget -text] [dict get [ztk::accessible $w] -name]]} { return $w }
    foreach c [winfo children $w] { if {[set got [find $text $c]] ne ""} { return $got } }
}
proc till {what condition} {
    set end [expr {[clock milliseconds] + 15000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what: [page::at] [expr {[winfo exists .note.text] ? [.note.text cget -text] : ""}]"; exit 1 }
        set ::tick 0; after 5 {set ::tick 1}; vwait ::tick
    }
    puts "ok $what"
}
proc press {text} { till "the button \"$text\" is there" "\[find [list $text]\] ne {}"; [find $text] invoke }
start::close
page::open Plugins
till "the plugins of the app are there" {[find "AIS targets"] ne ""}
chart::Dropped [list $folder/text.lkplug]
till "a damaged file says so" {[winfo exists .note.text] && [string match "text.lkplug is not a plugin*" [.note.text cget -text]]}
destroy .note
foreach {file button} {one Install two Update} {
    chart::Dropped [list $folder/$file.lkplug]
    till "the page asks about the file" {[page::at] eq "Install"}
    press $button
    till "it is on the list" {[page::at] eq "Plugins" && [find Test] ne ""}
}
till "the new version is there" {[dict get [plugin::Find org.example.test] version] eq "2.0"}
press Test
plugin::Grant org.example.test net.http 0
till "the core keeps the right off" {[dict get [lindex [dict get [plugin::Find org.example.test] rights] end] on] == 0 && $plugin::turn > 3}
press Uninstall
press "Yes, uninstall it"
till "it is gone" {[page::at] eq "Plugins" && [plugin::Find org.example.test] eq ""}
exit
