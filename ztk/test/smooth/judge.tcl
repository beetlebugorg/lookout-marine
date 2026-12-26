# The test of the recorder itself: made-up ways of a part, and what `judge` calls them.
#
#     lookout test/smooth/judge.tcl
source [file join [file dirname [file normalize [info script]]] smooth.tcl]
set bad 0
# BOXES is a list of {MS X Y WIDTH HEIGHT ?SEEN?} of the part .a in a window that stands.
proc is {want words boxes} {
    set looks [lmap b $boxes {
        lassign $b t x y w h seen
        list $t [list {. Toplevel 0 0 400 800 1} [list .a Frame $x $y $w $h [expr {$seen ne "0"}]]] 0
    }]
    set got [lsort -unique [lmap f [smooth::judge $looks] { lindex $f 1 }]]
    if {$got ne $want} { incr ::bad; puts "$words: \"$got\" and not \"$want\"" }
}
# FAR points in N steps, slower to the end
proc glide {n far} {
    set all {}
    for {set i 0} {$i <= $n} {incr i} { set p [expr {double($i) / $n}]; lappend all [list [expr {round(340 * $p)}] [expr {round($far * (1 - (1 - $p) ** 3))}] 0 50 50] }
    return $all
}
is {} "an even glide" [glide 30 200]
is {} "nothing moves" {{0 5 5 50 50} {12 5 5 50 50}}
is {} "2 points" {{0 5 5 50 50} {12 7 5 50 50}}
is jump "3 points in one picture" {{0 5 5 50 50} {12 8 5 50 50}}
is jump "larger in one picture" {{0 0 5 50 50} {12 0 5 50 90}}
is jump "from one side to the other" {{0 0 5 50 50} {12 260 5 50 50}}
is jump "out of sight for a moment, and then at another place" {{0 0 5 50 50} {12 0 5 50 50 0} {24 260 5 50 50}}
is {} "out of sight for a moment, and then at the same place" {{0 9 5 50 50} {12 9 5 50 50 0} {24 9 5 50 50}}
is {} "gone, and long after at another place" {{0 0 5 50 50} {12 0 5 50 50 0} {400 260 5 50 50}}
is back "one step back in a glide" {{0 0 0 50 50} {12 4 0 50 50} {24 10 0 50 50} {36 7 0 50 50} {48 14 0 50 50}}
is lurch "160 points in the middle of a glide" {{0 0 0 50 50} {12 8 0 50 50} {24 18 0 50 50} {36 28 0 50 50} {48 188 0 50 50} {60 198 0 50 50} {72 206 0 50 50} {84 210 0 50 50}}
is short "200 points in two pictures" {{0 0 0 50 50} {12 100 0 50 50} {24 200 0 50 50}}
puts [expr {$bad ? "$bad wrong" : "the recorder judges as it should"}]
exit [expr {$bad > 0}]
