# The first minute with new charts: some are ready, and orange boxes mark the rest.
# Which charts are ready first is never the same, so it takes more pictures, and a
# person chooses one: charts-coming-1300000-20 is at 1:1,300,000 with 20 percent done.
need {[dict size $hud::busywith] > 0} "no chart is under way"
::lookout::chart glide 0
proc done {} { tcl::mathfunc::max 0 {*}[lmap x [dict values $hud::busywith] { expr {[string is double -strict $x] ? $x : 0} }] }
set taken 0
foreach {part scale} {.1 1300000 .2 1300000 .3 400000 .4 400000 .55 1300000 .7 400000} {
    ::lookout::chart go -76.3 38.7 -scale $scale -rotation 0
    if {![wait {![dict size $hud::busywith] || [done] >= $part} 600000] || ![dict size $hud::busywith]} break
    wait 0 1500
    set name charts-coming-$scale-[expr {round([done] * 100)}]
    set f [open [file join $folder $name.png] wb]
    puts -nonewline $f [binary decode base64 [ztk::snapshot .]]
    close $f
    puts "ok      $name"
    incr taken
}
if {!$taken} { puts stderr "guide.tcl: the charts were ready before the first picture"; exit 1 }
