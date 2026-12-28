# Writes FOLDER/found.tsv as a run that is just as the golden says, for golden.sh. With a
# PART, the ways of its SIDE go in one picture, as a part does that somebody put at its
# new place with no motion.
#
#     lookout test/smooth/made-up.tcl GOLDEN FOLDER ?PART SIDE?
lassign $argv golden folder part side
set f [open $golden]
set lines [split [string trimright [read $f] \n] \n]
close $f
file mkdir $folder
set out [open [file join $folder found.tsv] w]
foreach line $lines {
    if {[string index $line 0] eq "#"} continue
    set rest [lassign [split $line \t] name kind]
    switch $kind {
        seen { puts $out "$name\tmade up\tpictures\t9\t9.0" }
        none { puts $out "$name\tmade up\tnot tried\tthe golden has none" }
        known { lassign $rest fault w s; puts $out "$name\tmade up\t9\t$fault\t$w\t$s\tmade up" }
        way {
            lassign $rest w s far ms a b c d end
            if {($far && $ms <= 40) || ($w eq $part && $s eq $side)} {
                puts $out "$name\tmade up\tway\t$w\t$s\t9,$far,$end"
                if {$ms > 40} { puts $out "$name\tmade up\t9\tjump\t$w\t$s\tmade up" }
                continue
            }
            # A way that goes there and back has no distance in the golden.
            if {!$far} { puts $out "$name\tmade up\tway\t$w\t$s\t9,10,[expr {$end + 10}] [expr {9 + $ms}],-10,$end"; continue }
            set was 0
            set steps {}
            foreach at {0 .2 .4 .6 .8 1} done [list 0.02 $a $b $c $d 1] {
                set now [expr {round($far * $done)}]
                lappend steps [expr {round(9 + $ms * $at)}],[expr {$now - $was}],[expr {$end - $far + $now}]
                set was $now
            }
            puts $out "$name\tmade up\tway\t$w\t$s\t[join $steps { }]"
        }
    }
}
close $out
exit 0
