# The features of the page "Charts" with the real core. shelf.sh makes the files
# in DIR and starts it.
#
# It presses each control as a finger does. A dialog of the system is the one
# thing that it cannot press, so it gives the answer of the person in its place.
#
# One line for each feature: the ID of ztk/features.md, "ok" or "FAILED", and what
# it saw.

lassign $argv dir
set root [file dirname [file dirname [file dirname [file normalize [info script]]]]]
set argv {}
source [file join $root app main.tcl]
source [file join $root test drive.tcl]
set drive::touch 1
set folder ""
source [file join $root test core pressed.tcl]

set bad 0
set n 0
# Runs BODY. It gives the words of the line, and an error is a failure.
proc feature {id body} {
    incr ::n
    if {[catch { uplevel #0 $body } said]} { incr ::bad; puts "$id FAILED [string map {\n " "} $said]" } else { puts "$id ok $said" }
}
proc need {what condition {ms 40000}} { if {![until $condition $ms]} { error "$what: [lookout::library progress], on the screen: [join [drive::names] {, }]" } }
proc now {{key state}} { dict get [lookout::library progress] $key }
proc set_of {name} { charts::Find $::dir/$name }
proc bytes {name} { set out {}; foreach p [lsort [glob $::dir/$name/*]] { set c [open $p rb]; lappend out $p [read $c]; close $c }; return $out }
# The picture of the chart changed from OLD in at most MS milliseconds
proc drawn {old {ms 8000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {[clock milliseconds] < $end} { if {[ztk::snapshot .chart] ne $old} { return 1 }; wait 50 }
    return 0
}
# The dialogs of the system give these answers.
set answer {}
proc tk_getOpenFile {args} { return $::answer }
proc tk_chooseDirectory {args} { return [lindex $::answer 0] }
proc tk_messageBox {args} { set ::asked [dict get $args -message]; return $::reply }

wait 1500
feature library.no-charts {
    need "the first screen" {[winfo exists .start]}
    set names [drive::names]
    foreach b {"Get free charts from NOAA" "Open a chart" "Choose an online chart" "Look around first"} { if {$b ni $names} { error "no \"$b\"" } }
    press "Look around first"
    need "the first screen goes" {![winfo exists .start]}
    set world [picture]
    show Charts
    if {![string match "*There is no chart on this device yet*" [join [drive::names]]]} { error "the page does not say that there is no chart" }
    set _ "the first screen gives 4 ways, and the page says that there is no chart"
}
feature library.add {
    set answer [list $dir/US5MD1MC.000]
    show Charts
    press "Add a file"
    need "the chart is on the list" {[set_of US5MD1MC.000] ne "" && [now] eq "done"}
    need "the chart is open" {[lookout::chart state] eq "open"}
    hide
    if {![drawn $world]} { error "the chart did not change" }
    set _ "a file with \"Add a file\": [charts::About [set_of US5MD1MC.000]]. It is on the chart"
}
feature library.add {
    set answer [list $dir/two]
    show Charts
    press "Add a folder"
    need "the folder is on the list" {[set_of two] ne "" && [now] eq "done" && [dict get [set_of two] charts] == 2}
    set _ "a folder with \"Add a folder\": [charts::About [set_of two]]"
}
feature library.list {
    show Charts
    set names [drive::names]
    foreach s [lookout::library list] {
        set path [dict get $s path]
        if {[charts::Name $path] ni $names} { error "no row \"[charts::Name $path]\"" }
        if {[charts::About $s] ni $names} { error "no words \"[charts::About $s]\"" }
    }
    set _ "[llength [lookout::library list]] rows, each with its name, its number of charts, and its size"
}
feature library.switch {
    hide
    lookout::chart follow 0
    lookout::chart go -76.4735 38.9665 -zoom 14
    wait 2500
    set on [picture]
    set name [charts::Name $dir/US5MD1MC.000]
    show Charts
    press $name -role "check box"
    need "the core has it off" {![dict get [set_of US5MD1MC.000] on]}
    hide
    if {![drawn $on]} { error "off, and the chart did not change" }
    wait 1500
    show Charts
    press $name -role "check box"
    need "the core has it on" {[dict get [set_of US5MD1MC.000] on]}
    hide
    lookout::chart go -76.4735 38.9665 -zoom 14
    set end [expr {[clock milliseconds] + 10000}]
    while {[ztk::snapshot .chart] ne $on && [clock milliseconds] < $end} { wait 100 }
    if {[picture] ne $on} { error "on again, and the picture did not go back" }
    set _ "off takes the chart away, and on brings the same picture back"
}
feature library.prepare {
    set answer [list $dir/many]
    show Charts
    press "Add a folder"
    need "the work starts" {[now] eq "working" && [now done] >= 1}
    set said [lsearch -inline [drive::names] "Getting ready*"]
    if {$said eq ""} { error "the page says nothing of the work" }
    set _ "\"$said\""
}
feature library.stop {
    press Stop
    need "it stops" {[now] eq "stopped"}
    set ready [dict get [set_of many] charts]
    if {$ready < 1 || $ready > 24} { error "$ready charts are ready" }
    set _ "Stop after $ready of 25 charts, and these stay"
}
feature library.prepare {
    show Charts
    press "[charts::Name $dir/many]: more"
    wait 400
    press "Get [charts::Count [dict get [set_of many] unprepared] file] ready"
    need "the rest is ready" {[now] eq "done" && [dict get [set_of many] charts] == 25} 180000
    set _ "the button of the set makes the rest: [charts::About [set_of many]]"
}
feature library.refused {
    set answer [list $dir/mixed]
    hide
    show Charts
    press "Add a folder"
    need "the good chart is ready" {[now] in {done failed} && [set_of mixed] ne "" && [dict get [set_of mixed] charts] == 1}
    wait 300
    set words [charts::About [set_of mixed]]
    if {![string match "*1 file did not open*" $words] || $words ni [drive::names]} { error "the row says \"$words\"" }
    set _ "\"$words\""
}
feature library.remove {
    set before [bytes many]
    hide
    show Charts
    press "[charts::Name $dir/many]: more"
    wait 400
    set reply cancel
    press "Remove from the list"
    wait 500
    if {[set_of many] eq ""} { error "Cancel removed it" }
    set reply ok
    press "Remove from the list"
    need "it leaves the list" {[set_of many] eq ""}
    if {[bytes many] ne $before} { error "a file of the person changed" }
    set _ "it asks \"$asked\", Cancel keeps it, OK removes it, and the 25 files of the person are the same"
}
feature library.drop {
    set before [llength [lookout::library list]]
    hide
    lookout::library remove $dir/two
    need "it is gone" {[set_of two] eq ""}
    event generate . <<Drop:DND_Files>> -data [list $dir/two]
    need "the drop is on the list" {[set_of two] ne "" && [dict get [set_of two] charts] == 2} 10000
    set _ "a folder that falls on the window comes to the list"
}
feature library.opened-file {
    set file [lindex [lookout::library charts] 0]
    if {$file eq ""} { error "there is no chart" }
    file copy -force $file $dir/given.pmtiles
    event generate . <<OpenFile>> -data $dir/given.pmtiles
    need "the file is on the list" {[set_of given.pmtiles] ne ""} 10000
    set _ "a file from another app comes to the list"
}
puts "$n checks, $bad failed"
exit [expr {$bad > 0}]
