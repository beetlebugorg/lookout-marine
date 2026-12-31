# The first minute with new charts: some are ready, and orange boxes mark the rest.
# Which charts are ready first is never the same, so the scene makes more pictures:
# charts-loading-1300000-20 is at 1:1,300,000 with 20 percent done. The guide shows
# charts-loading, a name that stays: the one at 1:1,300,000 with 20 percent, or the
# last one when the charts are ready before.
need {[dict size $hud::busywith] > 0} "no chart is under way"
::lookout::chart glide 0
proc done {} { tcl::mathfunc::max 0 {*}[lmap x [dict values $hud::busywith] { expr {[string is double -strict $x] ? $x : 0} }] }
set taken 0
set chosen 0
proc save {name} {
    set f [open [file join $::folder $name.png] wb]
    puts -nonewline $f [binary decode base64 [ztk::snapshot .]]
    close $f
    puts "ok      $name"
}
foreach {part scale} {.1 1300000 .2 1300000 .3 400000 .4 400000 .55 1300000 .7 400000} {
    ::lookout::chart go -122.5 37.8 -scale $scale -rotation 0
    if {![wait {![dict size $hud::busywith] || [done] >= $part} 600000] || ![dict size $hud::busywith]} break
    wait 0 1500
    set last charts-loading-$scale-[expr {round([done] * 100)}]
    save $last
    if {$part == .2} { save charts-loading; set chosen 1 }
    incr taken
}
if {!$taken} { puts stderr "guide.tcl: the charts were ready before the first picture"; exit 1 }
if {!$chosen} {
    file copy -force [file join $folder $last.png] [file join $folder charts-loading.png]
    puts "ok      charts-loading"
}
