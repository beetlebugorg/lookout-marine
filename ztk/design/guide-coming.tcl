# The first minute with new charts: some are ready, and orange boxes mark the rest.
need {[dict size $hud::busywith] > 0} "no chart is under way"
::lookout::chart glide 0
for {set i 0} {$i < 60} {incr i} {
    ::lookout::chart go -76.3 38.7 -scale 1300000 -rotation 0
    wait 0 500
    if {[dict size $hud::busywith] && [tcl::mathfunc::max 0 {*}[lmap x [dict values $hud::busywith] { expr {[string is double -strict $x] ? $x : 0} }]] > 0.35} break
}
wait 0 300
set f [open [file join $folder charts-coming.png] wb]
puts -nonewline $f [binary decode base64 [ztk::snapshot .]]
close $f
puts "ok      charts-coming, $hud::busywith"
