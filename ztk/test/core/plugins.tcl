# The pages of a plugin of somebody else, with the real core and a real module.
# test/core/plugins.sh starts it twice.
lassign $argv step folder
# The first one comes as a word of the command line.
set argv [expr {$step eq "first" ? [list $folder/one.lkplug] : ""}]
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
proc asks {button} {
    till "the page asks about the file" {[page::at] eq "Install"}
    press $button
    till "it is on the list" {[page::at] eq "Plugins" && [find Test] ne ""}
}
proc length {} { dict get [plugin::Setting org.example.test length] value }
proc runs {} { dict exists $::guest::works org.example.test }
proc web {} { foreach r [dict get [plugin::Find org.example.test] rights] { if {[dict get $r id] eq "http"} { return [dict get $r on] } } }
if {$step eq "again"} {
    till "the next start has it" {[runs] && [dict get [plugin::Find org.example.test] version] eq "2.0.0"}
    till "with its setting, and with the right still off" {[length] == 9 && ![web]}
    page::open Plugins
    press Test
    press Uninstall
    press "Yes, uninstall it"
    till "it is gone" {[page::at] eq "Plugins" && [plugin::Find org.example.test] eq "" && ![runs]}
    exit
}
till "the page asks first" {[page::at] eq "Install"}
till "nothing of it runs before the yes" {[plugin::Find org.example.test] eq "" && ![runs]}
asks Install
till "it runs" {[runs]}
plugin::Set org.example.test length 9
till "the plugins of the app are there" {[find "Ships (AIS)"] ne ""}
chart::Dropped [list $folder/text.lkplug]
till "a damaged file says so" {[winfo exists .note.text] && [string match "The file is damaged, or it is no plugin*" [.note.text cget -text]]}
destroy .note
# The second one comes as from the Finder or a mail.
ztk::inject . file $folder/two.lkplug
asks Update
till "the new version is there" {[dict get [plugin::Find org.example.test] version] eq "2.0.0" && [length] == 9}
press Test
plugin::Grant org.example.test http 0
till "a right goes off" {![web]}
exit
