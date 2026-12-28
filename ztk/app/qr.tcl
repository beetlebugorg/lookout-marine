# QR codes, from examples/workshop of ztk (ISO/IEC 18004): the text in byte
# mode, with error correction level M, in the smallest version from 1 to
# 10 that holds it (up to 213 bytes).
#
# The algorithm: the bits are the mode 0100, the count of bytes, the
# bytes, a terminator, and the pad bytes 0xEC 0x11 up to the data size
# of the version. The data codewords split into blocks, and each block
# gets its Reed-Solomon codewords over GF(256) with the polynomial 0x11D.
# The codewords go out one column of the blocks at a time, the data and
# then the correction. The matrix has the three finder patterns, the
# alignment patterns, the timing lines, and the version bits from
# version 7. The bits fill the other modules in pairs of columns, up and
# down from the bottom right. Each of the 8 masks flips some of those
# modules; the one with the least penalty (runs, 2x2 blocks, finder-like
# lines, and the balance of dark) stays, and its format bits (BCH code
# 0x537, xor 0x5412) go next to the finders.
#
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::qr {
    # For each version: the codewords in all, the correction codewords of
    # a block, and the blocks as {count data} pairs, at level M.
    variable spec {
        1 {26 10 {1 16}}
        2 {44 16 {1 28}}
        3 {70 26 {1 44}}
        4 {100 18 {2 32}}
        5 {134 24 {2 43}}
        6 {172 16 {4 27}}
        7 {196 18 {4 31}}
        8 {242 22 {2 38 2 39}}
        9 {292 22 {3 36 2 37}}
        10 {346 26 {4 43 1 44}}
    }
    variable align {
        1 {} 2 {6 18} 3 {6 22} 4 {6 26} 5 {6 30} 6 {6 34}
        7 {6 22 38} 8 {6 24 42} 9 {6 26 46} 10 {6 28 50}
    }
    # The tables of GF(256): exp and log.
    variable exp {}
    variable log
    set x 1
    for {set i 0} {$i < 255} {incr i} {
        lappend exp $x
        set log($x) $i
        set x [expr {$x << 1}]
        if {$x & 0x100} { set x [expr {$x ^ 0x11D}] }
    }
}

proc ::qr::Mul {a b} {
    variable exp; variable log
    if {$a == 0 || $b == 0} { return 0 }
    lindex $exp [expr {($log($a) + $log($b)) % 255}]
}

# The N correction codewords of the list DATA.
proc ::qr::Correction {data n} {
    variable exp
    # The generator: the product of (x - a^i) for i below N, with the
    # coefficient of the highest power first, that one left out.
    set g [lrepeat $n 0]
    lset g end 1
    set root 1
    for {set i 0} {$i < $n} {incr i} {
        for {set j 0} {$j < $n} {incr j} {
            set v [Mul [lindex $g $j] $root]
            if {$j + 1 < $n} { set v [expr {$v ^ [lindex $g [expr {$j + 1}]]}] }
            lset g $j $v
        }
        set root [Mul $root 2]
    }
    set r [lrepeat $n 0]
    foreach b $data {
        set f [expr {$b ^ [lindex $r 0]}]
        set r [lrange $r 1 end]
        lappend r 0
        for {set j 0} {$j < $n} {incr j} {
            lset r $j [expr {[lindex $r $j] ^ [Mul [lindex $g $j] $f]}]
        }
    }
    return $r
}

# The matrix of TEXT: a list of rows, each a list of 1 (dark) and 0. With
# MASK from 0 to 7, that mask, else the best one.
proc ::qr::matrix {text {mask -1}} {
    variable spec
    set bytes [encoding convertto utf-8 $text]
    set len [string length $bytes]
    # The smallest version.
    set version 0
    foreach {v s} $spec {
        lassign $s total ec blocks
        set cap 0
        foreach {c d} $blocks { incr cap [expr {$c * $d}] }
        set need [expr {4 + ($v < 10 ? 8 : 16) + 8 * $len}]
        if {$need <= 8 * $cap} { set version $v; break }
    }
    if {!$version} { error "the text is too long for a QR code: $len bytes, at most 213" }
    # The bits.
    set bits 0100
    append bits [format %0*b [expr {$version < 10 ? 8 : 16}] $len]
    binary scan $bytes cu* codes
    foreach c $codes { append bits [format %08b $c] }
    set max [expr {8 * $cap}]
    append bits [string repeat 0 [expr {min(4, $max - [string length $bits])}]]
    append bits [string repeat 0 [expr {(8 - [string length $bits] % 8) % 8}]]
    set data {}
    for {set i 0} {$i < [string length $bits]} {incr i 8} {
        lappend data [expr "0b[string range $bits $i [expr {$i + 7}]]"]
    }
    for {set p 0} {[llength $data] < $cap} {incr p} {
        lappend data [expr {$p % 2 ? 0x11 : 0xEC}]
    }
    # The blocks and their interleave.
    set dblocks {}
    set eblocks {}
    set at 0
    foreach {c d} $blocks {
        for {set k 0} {$k < $c} {incr k} {
            set b [lrange $data $at [expr {$at + $d - 1}]]
            incr at $d
            lappend dblocks $b
            lappend eblocks [Correction $b $ec]
        }
    }
    set words {}
    set longest 0
    foreach b $dblocks { set longest [expr {max($longest, [llength $b])}] }
    for {set i 0} {$i < $longest} {incr i} {
        foreach b $dblocks { if {$i < [llength $b]} { lappend words [lindex $b $i] } }
    }
    for {set i 0} {$i < $ec} {incr i} {
        foreach b $eblocks { lappend words [lindex $b $i] }
    }
    set stream ""
    foreach w $words { append stream [format %08b $w] }
    # The patterns.
    set size [expr {17 + 4 * $version}]
    Init $size
    Functions $version $size
    # The bits, two columns at a time.
    set i 0
    set n [string length $stream]
    for {set right [expr {$size - 1}]} {$right >= 1} {incr right -2} {
        if {$right == 6} { set right 5 }
        set up [expr {(($right + 1) & 2) == 0}]
        for {set v 0} {$v < $size} {incr v} {
            set y [expr {$up ? $size - 1 - $v : $v}]
            foreach x [list $right [expr {$right - 1}]] {
                if {[Fixed $x $y]} continue
                Set $x $y [expr {$i < $n ? [string index $stream $i] : 0}] 0
                incr i
            }
        }
    }
    # The mask.
    variable m
    set base [array get m]
    if {$mask < 0} {
        set best ""
        for {set k 0} {$k < 8} {incr k} {
            array set m $base
            Mask $k $size
            Format $k $size
            set p [Penalty $size]
            if {$best eq "" || $p < $best} { set best $p; set mask $k }
        }
        array set m $base
    }
    Mask $mask $size
    Format $mask $size
    set rows {}
    for {set y 0} {$y < $size} {incr y} {
        set row {}
        for {set x 0} {$x < $size} {incr x} { lappend row $m($x,$y) }
        lappend rows $row
    }
    return $rows
}

proc ::qr::Init {size} {
    variable m; variable fixed
    array unset m
    array unset fixed
    for {set y 0} {$y < $size} {incr y} {
        for {set x 0} {$x < $size} {incr x} { set m($x,$y) 0 }
    }
}

proc ::qr::Set {x y v {fix 1}} {
    variable m; variable fixed
    set m($x,$y) $v
    if {$fix} { set fixed($x,$y) 1 }
}

proc ::qr::Fixed {x y} {
    variable fixed
    info exists fixed($x,$y)
}

proc ::qr::Functions {version size} {
    variable align
    # The timing lines.
    for {set i 0} {$i < $size} {incr i} {
        Set 6 $i [expr {$i % 2 == 0}]
        Set $i 6 [expr {$i % 2 == 0}]
    }
    # The finders and their separators.
    foreach {cx cy} [list 3 3 [expr {$size - 4}] 3 3 [expr {$size - 4}]] {
        for {set dy -4} {$dy <= 4} {incr dy} {
            for {set dx -4} {$dx <= 4} {incr dx} {
                set x [expr {$cx + $dx}]
                set y [expr {$cy + $dy}]
                if {$x < 0 || $y < 0 || $x >= $size || $y >= $size} continue
                set d [expr {max(abs($dx), abs($dy))}]
                Set $x $y [expr {$d != 2 && $d != 4}]
            }
        }
    }
    # The alignment patterns, but where a finder is.
    set at [dict get $align $version]
    set last [expr {[llength $at] - 1}]
    foreach i [lsearch -all $at *] {
        foreach j [lsearch -all $at *] {
            if {($i == 0 && $j == 0) || ($i == 0 && $j == $last) || ($i == $last && $j == 0)} continue
            set cx [lindex $at $i]
            set cy [lindex $at $j]
            for {set dy -2} {$dy <= 2} {incr dy} {
                for {set dx -2} {$dx <= 2} {incr dx} {
                    Set [expr {$cx + $dx}] [expr {$cy + $dy}] [expr {max(abs($dx), abs($dy)) != 1}]
                }
            }
        }
    }
    # The room of the format bits, set by Format, and the dark module.
    Format 0 $size
    Set 8 [expr {$size - 8}] 1
    # The version bits.
    if {$version >= 7} {
        set rem $version
        for {set i 0} {$i < 12} {incr i} { set rem [expr {($rem << 1) ^ (($rem >> 11) * 0x1F25)}] }
        set bits [expr {($version << 12) | $rem}]
        for {set i 0} {$i < 18} {incr i} {
            set bit [expr {($bits >> $i) & 1}]
            set a [expr {$size - 11 + $i % 3}]
            set b [expr {$i / 3}]
            Set $a $b $bit
            Set $b $a $bit
        }
    }
}

# The 15 format bits of level M and MASK, in both copies.
proc ::qr::Format {mask size} {
    set data [expr {(0 << 3) | $mask}]
    set rem $data
    for {set i 0} {$i < 10} {incr i} { set rem [expr {($rem << 1) ^ (($rem >> 9) * 0x537)}] }
    set bits [expr {(($data << 10) | $rem) ^ 0x5412}]
    for {set i 0} {$i <= 5} {incr i} { Set 8 $i [expr {($bits >> $i) & 1}] }
    Set 8 7 [expr {($bits >> 6) & 1}]
    Set 8 8 [expr {($bits >> 7) & 1}]
    Set 7 8 [expr {($bits >> 8) & 1}]
    for {set i 9} {$i < 15} {incr i} { Set [expr {14 - $i}] 8 [expr {($bits >> $i) & 1}] }
    for {set i 0} {$i < 8} {incr i} { Set [expr {$size - 1 - $i}] 8 [expr {($bits >> $i) & 1}] }
    for {set i 8} {$i < 15} {incr i} { Set 8 [expr {$size - 15 + $i}] [expr {($bits >> $i) & 1}] }
}

proc ::qr::Mask {k size} {
    variable m
    for {set y 0} {$y < $size} {incr y} {
        for {set x 0} {$x < $size} {incr x} {
            if {[Fixed $x $y]} continue
            set flip [switch $k {
                0 {expr {($x + $y) % 2 == 0}}
                1 {expr {$y % 2 == 0}}
                2 {expr {$x % 3 == 0}}
                3 {expr {($x + $y) % 3 == 0}}
                4 {expr {($y / 2 + $x / 3) % 2 == 0}}
                5 {expr {$x * $y % 2 + $x * $y % 3 == 0}}
                6 {expr {($x * $y % 2 + $x * $y % 3) % 2 == 0}}
                7 {expr {(($x + $y) % 2 + $x * $y % 3) % 2 == 0}}
            }]
            if {$flip} { set m($x,$y) [expr {!$m($x,$y)}] }
        }
    }
}

# The penalty of the matrix: runs of 5 or more, 2x2 blocks, lines like a
# finder, and the balance of dark and light.
proc ::qr::Penalty {size} {
    variable m
    set p 0
    set dark 0
    foreach dir {row col} {
        for {set a 0} {$a < $size} {incr a} {
            set line ""
            for {set b 0} {$b < $size} {incr b} {
                append line [expr {$dir eq "row" ? $m($b,$a) : $m($a,$b)}]
            }
            foreach run [regexp -all -inline {0{5,}|1{5,}} $line] { incr p [expr {[string length $run] - 2}] }
            set pad "0000${line}0000"
            incr p [expr {40 * [llength [regexp -all -inline {(?=00001011101)} $pad]]}]
            incr p [expr {40 * [llength [regexp -all -inline {(?=10111010000)} $pad]]}]
            if {$dir eq "row"} { incr dark [string length [string map {0 {}} $line]] }
        }
    }
    for {set y 0} {$y < $size - 1} {incr y} {
        for {set x 0} {$x < $size - 1} {incr x} {
            set c $m($x,$y)
            if {$m([expr {$x + 1}],$y) == $c && $m($x,[expr {$y + 1}]) == $c && $m([expr {$x + 1}],[expr {$y + 1}]) == $c} { incr p 3 }
        }
    }
    set pct [expr {100.0 * $dark / ($size * $size)}]
    incr p [expr {10 * int(abs($pct - 50) / 5)}]
    return $p
}

# Draws the QR code of TEXT on canvas C at X Y, each module UNIT pixels,
# dark modules in COLOR, with the quiet zone of 4 modules in BG. Gives
# the side in pixels.
proc ::qr::draw {c x y unit text {color #0c0b0a} {bg #f4efe6} {tag qr}} {
    set rows [matrix $text]
    set n [llength $rows]
    set side [expr {($n + 8) * $unit}]
    $c create rectangle $x $y [expr {$x + $side}] [expr {$y + $side}] -fill $bg -outline "" -tags $tag
    set y0 [expr {$y + 4 * $unit}]
    set x0 [expr {$x + 4 * $unit}]
    set j 0
    foreach row $rows {
        set i 0
        foreach d $row {
            if {$d} {
                set px [expr {$x0 + $i * $unit}]
                set py [expr {$y0 + $j * $unit}]
                $c create rectangle $px $py [expr {$px + $unit}] [expr {$py + $unit}] -fill $color -outline "" -tags $tag
            }
            incr i
        }
        incr j
    }
    return $side
}
