# Asks the real core what is at each place of a grid, and writes the answers for a
# board with no core. APP is the tree of the app, OUT a folder.
set APP APP
set OUT OUT
set west -76.505; set east -76.435; set south 38.955; set north 39.000
set nx 500; set ny 414
set stop 400
source $APP/app/main.tcl
set things [dict create]; set answers [dict create]; array set grid {}
set asked 0; set back 0; set total [expr {$nx * $ny}]; if {$stop} { set total $stop }
proc Id {name key} {
    upvar #0 $name d
    if {![dict exists $d $key]} { dict set d $key [dict size $d] }
    dict get $d $key
}
proc More {} {
    while {$::asked < $::total && $::asked - $::back < 32} {
        set n $::asked; incr ::asked
        if {$::stop} { set n [expr {$n * 517 % ($::nx * $::ny)}] }
        set lon [expr {$::west + ($n % $::nx + .5) * ($::east - $::west) / $::nx}]
        set lat [expr {$::north - ($n / $::nx + .5) * ($::north - $::south) / $::ny}]
        ::lookout::pick at $lon $lat -command [list Got $n]
    }
}
proc Got {n status value args} {
    if {$status ne "ok"} { puts "BAKE error $n $value"; set value {} }
    set ids [lmap thing $value {
        dict unset thing raw; dict set thing source {}
        Id things $thing
    }]
    set ::grid($n) [Id answers $ids]
    incr ::back
    if {$::back % 20000 == 0} { puts "BAKE $::back of $::total, [expr {([clock milliseconds] - $::t0) / 1000}] s, [dict size $::things] things, [dict size $::answers] answers" }
    if {$::back == $::total} { ::lookout::mariner set depth-unit $::was; Write; after 800 exit; return }
    More
}
proc Write {} {
    puts "BAKE done $::back in [expr {[clock milliseconds] - $::t0}] ms, [dict size $::things] things, [dict size $::answers] answers"
    if {$::stop} return
    set f [open $::OUT/answers.tcl w]; fconfigure $f -encoding utf-8
    puts $f [list set ::ask::box [list $::west $::south $::east $::north $::nx $::ny]]
    puts $f [list set ::ask::things [dict keys $::things]]
    puts $f [list set ::ask::answers [dict keys $::answers]]
    close $f
    set f [open $::OUT/grid.bin wb]
    for {set n 0} {$n < $::total} {incr n} { puts -nonewline $f [binary format S $::grid($n)] }
    close $f
}
after 2500 {
    start::close
    set was [::lookout::mariner get depth-unit]
    ::lookout::mariner set depth-unit meters
    ::lookout::chart go -76.4700 38.9775 -zoom 15.6
    after 2500 { set t0 [clock milliseconds]; More }
}
