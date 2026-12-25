# test/core/kinds.sh runs this.
#: test library.add-1 {each kind of file makes a set with the right count, and the files stay as they are}
#: test library.drop-2 {a cell and a picture that a person drops go the way of the dialog, with the real core}
lassign $argv dir lon lat
set argv ""
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
proc pass {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { set ::tick 0; after 5 {set ::tick 1}; vwait ::tick } }
proc check {what condition} {
    set end [expr {[clock milliseconds] + 60000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what: [::lookout::library progress] [::lookout::library list]\n[expr {[info exists ::classes] ? $::classes : ""}]"; exit 1 }
        pass 20
    }
    puts "ok $what"
}
# The charts and the pictures of the set NAME, when all of it is ready
proc counts {name} {
    set s [charts::Find $::dir/$name]
    if {$s eq "" || ![dict get $s read] || [dict get $s unprepared] || [dict get [::lookout::library progress] state] in {reading working}} return
    list [dict get $s charts] [dict get $s pictures]
}
proc answer {status list} { set ::found $list }
# The number of buoys at the place of the one that the update deletes
# How many objects of this class are at the place
proc at {lon lat class} {
    ::lookout::chart go $lon $lat -scale 5000
    pass 300
    set ::found ""
    ::lookout::pick at $lon $lat -command answer
    pass 300
    set ::classes [lmap f $::found { dict get $f class }]
    llength [lsearch -all $::classes $class]
}
proc buoys {} { at $::lon $::lat BOYLAT }
proc drop {path} { event generate . <<Drop:DND_Files>> -data [list $path]; update }

wm geometry . 800x600
splash::done
start::over
proc tk_getOpenFile {args} { return [list $::dir/cell/US5MD1MC.000] }
chart::choose
check "a cell" {[counts cell/US5MD1MC.000] eq {1 0}}
check "it has the buoy" {[::lookout::chart state] eq "open" && [buoys] == 1}
::lookout::library remove $dir/cell/US5MD1MC.000
check "it is gone" {[::lookout::library list] eq ""}
proc tk_chooseDirectory {args} { return $::dir/updated }
chart::folder
check "a folder with a cell and its update is one chart" {[counts updated] eq {1 0}}
check "the update deleted the buoy" {[::lookout::chart state] eq "open" && [buoys] == 0}
chart::Add [list $dir/set.zip]
check "an exchange set as a ZIP file" {[counts set.zip] eq {3 0}}
chart::Add [list $dir/ready.pmtiles]
check "a prepared chart" {[counts ready.pmtiles] eq {1 0}}
drop $dir/sheet.kap
check "a KAP that a person drops" {[counts sheet.kap] eq {0 1}}
drop $dir/folder
check "a folder with three MBTiles files that a person drops" {[counts folder] eq {0 3}}
drop $dir/cell/US5MD1MC.000
check "a cell that a person drops" {[counts cell/US5MD1MC.000] eq {1 0}}
check "each one has a row" {[page::at] eq "Charts" && [llength [::lookout::library list]] == 6}
foreach s [::lookout::library list] { ::lookout::library remove [dict get $s path] }
check "all are gone" {[::lookout::library list] eq ""}
chart::Add [list $dir/s101]
check "a chart of S-101 and its update are one chart" {[counts s101] eq {1 0}}
check "it opens" {[::lookout::chart state] eq "open"}
if {[file exists $dir/s101/101TESTAA.001]} { check "the obstruction of the update is there" {[at -76.45 38.95 Obstruction] == 1} }
check "each one has a row" {[page::at] eq "Charts" && [llength [::lookout::library list]] == 1}
pass 300
exit
