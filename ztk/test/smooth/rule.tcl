# The test of the rule `smooth::judge`, on looks that are written here by hand so
# that each fault is certain. Run it with the app:
#
#     zig-out/bin/lookout test/smooth/rule.tcl
#
# It exits 1 and names the case when the rule misses a fault or names one that is
# not there. It needs no window and no boat.
source [file join [file dirname [file normalize [info script]]] smooth.tcl]

# A look for one part: its y alone changes. T is the time, Y the place. The part
# is a Frame of 10 by 10 at x 0. `mapped` is 1.
proc look {t y} { list $t [list [list .box Frame 0 $y 10 10 1]] }
# The looks of a series of {T Y}: the place of the part at each moment.
proc looks {pairs} { lmap p $pairs { look [lindex $p 0] [lindex $p 1] } }
# The kinds of fault in a run of looks, sorted and joined.
proc kinds {pairs} { join [lsort -unique [lmap f [smooth::judge [looks $pairs]] { lindex $f 1 }]] " " }

set bad 0
proc expect {name want got} {
    if {$want eq $got} { puts "ok   $name: {$got}" ; return }
    puts "FAIL $name: want {$want}, got {$got}"
    incr ::bad
}

# A way of equal steps: no fault at all.
expect even {} [kinds {{0 100} {0 110} {12 120} {24 130} {36 140}}]
# An even way that reverses once, from where it is, is only a step back.
expect back {back} [kinds {{0 100} {0 104} {12 108} {24 106} {36 104} {48 102}}]
# A picture where nothing moves in the middle: 48 ms between two changes.
expect hold {hold} [kinds {{0 100} {0 110} {48 120} {60 130}}]
# A step much larger than its neighbors: 40 in the middle of 2s.
expect lurch {lurch} [kinds {{0 100} {0 102} {12 104} {24 106} {36 108} {48 148} {60 150}}]
# An end with a jump: the last step is four times the one before it.
expect endjump {endjump} [kinds {{0 100} {0 108} {12 116} {24 124} {36 126} {48 134}}]
# A part that shows at its last place before it comes in: the first value is the
# value it ends at.
expect pop {back pop} [kinds {{0 100} {0 120} {12 114} {24 108} {36 112} {48 116} {60 120}}]
# It stood at 120, went away in one step, and came in: the page of #138.
expect pop-stood {back lurch pop turn} [kinds {{0 120} {8 200} {20 180} {32 160} {44 140} {56 130} {68 120}}]
# An even way in from 200 has no fault.
expect in {} [kinds {{0 200} {12 180} {24 164} {36 150} {48 138} {60 128} {72 122} {84 120}}]
# A turn that does not begin where the card is: it snaps around in one picture.
expect turn {back turn} [kinds {{0 100} {0 120} {12 100}}]

if {$bad} { puts "$bad case(s) failed"; exit 1 }
puts "all cases pass"
