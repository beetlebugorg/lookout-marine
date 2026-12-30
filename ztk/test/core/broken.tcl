#: test library.add-3 {a file that is no chart, and a damaged one, say so in words, and nothing that was there goes}
# See broken.sh. Each file comes to the list first, and then as a file that a
# person opens in Lookout.
lassign $argv dir
set argv ""
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
set failed 0
proc check {what ok {more ""}} {
    puts [expr {$ok ? "ok $what" : "FAILED $what: $more"}]
    if {!$ok} { incr ::failed }
}
proc pass {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { after 5 {set ::tick 1}; vwait ::tick } }
proc until {condition} {
    set end [expr {[clock milliseconds] + 20000}]
    while {![uplevel #0 [list expr $condition]]} { if {[clock milliseconds] > $end} { return 0 }; pass 10 }
    return 1
}
# What the app says now, on the page or at the edge of the chart
proc said {} {
    set out {}
    if {[winfo exists .note]} { lappend out [.note.text cget -text] }
    foreach {path why} $::charts::failed { lappend out "[file tail $path]: $why" }
    join $out " / "
}
proc sets {} { lsort [lmap s [::lookout::library list] { dict get $s path }] }

wm geometry . 800x600
splash::done
start::over
chart::Add [list $dir/good/US3CU1EF.000]
check "the good chart is open" [until {[lindex [::lookout::chart state] 0] eq "open" && [llength [::lookout::library charts]] == 1}] [said]
set before [list [sets] [::lookout::library charts]]

foreach f [list {*}[lsort [glob $dir/bad/*]] $dir/folder $dir/nothing $dir/gone.000] {
    set name [file tail $f]
    # A long name is cut, and its end is still there.
    set end [string range $name end-6 end]
    # A prepared chart that a person opens as a file goes to the core at once.
    foreach how {Dropped open} {
        set ::charts::failed {}
        screen::note ""
        if {$how eq "open"} page::close
        chart::$how [list $f]
        set ok [until {[string first $::end [said]] >= 0 && [sets] eq [lindex $::before 0]}]
        pass 60
        set words [said]
        check "$how $name: $words" [expr {$ok && [regexp {no chart|could not be read|a part of it is missing} $words]}]
        set now [list [sets] [::lookout::library charts]]
        # On a busy computer the chart can still be on its way back.
        if {$now ne $before || $::chart::loose ne "" || ![until {[chart::There]}]} {
            check "$how $name: the good chart stays" 0 "$now, loose $::chart::loose, [::lookout::chart state]"
        }
    }
}
# A folder as a person downloads it: a good ZIP file, two broken ones, and one of photos.
set ::charts::failed {}
screen::note ""
page::close
chart::Add [list $dir/mix]
check "the good ZIP file of a folder is on the list" [until {"$::dir/mix/good.zip" in [sets] && $::ready::asked eq ""}] [sets]
check "each broken one has its name and its reason, and the photos have none: [said]" [expr {[regexp {2 files did not open: cut.zip, empty.zip} [said]] && [lmap f [dict keys $charts::failed] { file tail $f }] eq "cut.zip empty.zip" && [regexp -all {a part of it is missing} [said]] == 2}]
commands::run zoom-in
check "the keys still work on the good chart" [until {[commands::can zoom-in]}]

# The chart opens without its update, and draws as a complete one does.
chart::Add [list $dir/gap]
proc gap {} { lsearch -inline -index 1 [::lookout::library list] $::dir/gap }
check "a chart with a damaged update opens" [until {[gap] ne "" && [dict get [gap] charts] == 1}] [gap]
check "the page of its set says what it lacks" [until {[string match "*1 chart is missing an update*" [charts::About [gap]]] && [dict get [gap] incomplete] eq "US3CU1EF"}] [gap]
check "the line at the top says so" [until {[lindex [hud::Status] 0] eq "Old charts may be missing a danger"}] [hud::Status]
exit [expr {$failed > 0}]
