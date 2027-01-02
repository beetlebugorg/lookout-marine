# Reads the .spec files. A file is plain text: a line with no space before it begins a
# part, and the lines with two spaces below it belong to it. Nothing in a file is run.
namespace eval spec {
    variable known {sign words more ink text side not only state when unless below belowink value end endink press then switch steps least choice at field done first second label unit age room width lines picture lead fill spare menu high}
    variable look {}; variable kinds {button row label card pair answers note number strip tag}
}

proc spec::fail {file n why} { error "$file, line $n: $why" }

# The words of a line; what stands in quotes is one word.
proc spec::words {text} {
    set out {}
    foreach {- quoted plain} [regexp -all -inline {"([^"]*)"|([^\s"]+)} $text] {
        lappend out [expr {$plain ne "" ? $plain : $quoted}]
    }
    return $out
}
# "fill none, ink go, chosen" as a dictionary: a name alone is 1.
proc spec::props {text} {
    set out {}; set part ""; set in 0
    foreach c [split "$text," {}] {
        if {$c eq "\""} { set in [expr {!$in}] }
        if {$c eq "," && !$in} {
            set w [words $part]; set part ""
            if {[llength $w]} { dict set out [lindex $w 0] [expr {[llength $w] == 1 ? 1 : [llength $w] == 2 ? [lindex $w 1] : [lrange $w 1 end]}] }
        } else { append part $c }
    }
    return $out
}
# {NUMBER DEEP TEXT} of each line that says something. A "#" begins a remark, but not in a color.
proc spec::lines {file} {
    set f [open $file]; fconfigure $f -encoding utf-8; set data [read $f]; close $f
    set out {}; set n 0
    foreach line [split $data \n] {
        incr n
        if {[string match "#*" [string trim $line]] || [string trim $line] eq ""} continue
        lappend out [list $n [string match " *" $line] [string trim $line]]
    }
    return $out
}

proc spec::readLook {file} {
    set look [dict create name "" colors {} text {} sizes {} control {} differ {} rules {}]
    set part ""
    foreach line [lines $file] {
        lassign $line n deep text
        set w [words $text]
        if {!$deep} {
            set part [lindex $w 0]
            switch $part {
                look { dict set look name [lrange $w 1 end] }
                colors - text - sizes - differ - rules {}
                control { set control [lindex $w 1]; dict set look control $control [dict create for [lindex $w 2] props {} states {}] }
                default { fail $file $n "\"$part\" is no part of a look" }
            }
            continue
        }
        set name [lindex $w 0]
        switch $part {
            colors {
                foreach c [lrange $w 1 3] { if {![regexp {^#[0-9a-f]{6}$} $c]} { fail $file $n "\"$c\" is no color" } }
                dict set look colors $name [dict create day [lindex $w 1] dusk [lindex $w 2] night [lindex $w 3] for [lindex $w 4]]
            }
            text { dict set look text $name [dict create size [lindex $w 1] weight [lindex $w 2] line [lindex $w 3] for [lindex $w 4]] }
            sizes { dict set look sizes $name [dict create mouse [lindex $w 1] finger [lindex $w 2] for [lindex $w 3]] }
            differ { dict lappend look differ $w }
            rules { dict lappend look rules [list [lrange $w 0 end-1] [lindex $w end]] }
            control {
                if {$name eq "state"} {
                    dict set look control $control states [lindex $w 1] [dict create for [lindex $w 2] {*}[props [lindex [regexp -inline {"[^"]*"\s*(.*)$} $text] 1]]]
                } elseif {$name eq "as"} {
                    dict set look control $control states [dict get $look control [lindex $w 1] states]
                    dict set look control $control props [dict get $look control [lindex $w 1] props]
                } else { dict set look control $control props [dict merge [dict get $look control $control props] [props $text]] }
            }
            default { fail $file $n "this line belongs to nothing" }
        }
    }
    return $look
}

proc spec::readScreen {file} {
    variable kinds; variable known
    set s [dict create file [file tail $file] name "" look look.spec for "" sizes {} parts {} moments {} show {} draw {} compare {} devices {} tables {}]
    set top ""
    foreach line [lines $file] {
        lassign $line n deep text
        set w [words $text]; set first [lindex $w 0]
        if {$deep && $top eq "screen"} { dict set s $first [lindex $w 1]; continue }
        if {$deep && $top eq "table"} { dict set s tables $title [lappend cells $w]; continue }
        if {$deep} {
            if {![regexp {^([a-z]+) ([a-z0-9-]+)(?::\s*(.*))?$} $text -> kind name rest] || $kind ni $kinds} { fail $file $n "write KIND NAME: what it has. KIND is one of $kinds" }
            foreach k [dict keys [props $rest]] { if {$k ni $known} { fail $file $n "\"$k\" is nothing that a $kind can have" } }
            dict set s parts $top children $name [dict create kind $kind {*}[props $rest]]
            continue
        }
        switch $first {
            screen { dict set s name [lrange $w 1 end]; set top screen }
            size {
                if {![regexp {^size ([a-z0-9-]+)\s+(\d+)\s+(\d+)\s+(mouse|finger)(?:\s+"([^"]*)")?(?::\s*(.*))?$} $text -> name W H hand title rest]} { fail $file $n "write size NAME WIDTH HEIGHT mouse | finger \"DEVICE\": inset TOP RIGHT FOOT LEFT" }
                set z [dict merge {inset {0 0 0 0} device "" like "" notch {} round 0 clock 0} [props $rest] [dict create w $W h $H hand $hand title [expr {$title eq "" ? [string totitle $name] : $title}]]]
                foreach k [dict keys $z] { if {$k ni {inset device like notch round clock w h hand title}} { fail $file $n "\"$k\" is nothing that a size can have" } }
                if {[llength [dict get $z inset]] != 4} { fail $file $n "an inset has four numbers: top, right, foot, left" }
                if {[llength [dict get $z notch]] ni {0 4}} { fail $file $n "a notch has four numbers: x, y, width, height" }
                if {[dict get $z like] ne "" && ![dict exists $s sizes [dict get $z like]]} { fail $file $n "there is no size \"[dict get $z like]\" above this line" }
                dict set s sizes $name $z
            }
            table { set top table; set title [lindex $w 1]; set cells [list [lrange $w 2 end]]; dict set s tables $title $cells }
            bar - window - plain - page - menu - popup - message - hang - float - mark - ruler {
                if {![regexp {^[a-z]+ ([a-z0-9-]+):\s*(.*)$} $text -> top rest]} { fail $file $n "write $first NAME: where it stands" }
                dict set s parts $top [dict create kind $first {*}[props $rest] children {}]
            }
            moment { dict set s moments [lindex $w 1] [dict create for [lindex $w 2] has [props [lindex [regexp -inline {"[^"]*"\s*(.*)$} $text] 1]]] }
            show - draw - compare - devices { dict lappend s $first [lrange $w 1 end] }
            default { fail $file $n "\"$first\" is no part of a screen" }
        }
    }
    # A name that is spelled wrong would show nothing, and nobody would see why.
    set all [dict keys [dict get $s moments]]
    dict for {part p} [dict get $s parts] { dict for {n c} [dict merge [dict create $part [dict remove $p children]] [dict get $p children]] { foreach k {when unless} { if {[dict exists $c $k]} { foreach m [dict get $c $k] { if {$m ni $all} { error "$file: $n names the moment \"$m\", and there is none" } } } } } }
    return $s
}

proc spec::size {name hand} {
    variable look
    if {[string is integer -strict $name]} { return $name }
    if {![dict exists $look sizes $name]} { error "no size has the name \"$name\" in the look" }
    return [dict get $look sizes $name $hand]
}
proc spec::color {name scheme} {
    variable look
    if {![dict exists $look colors $name]} { error "no color has the name \"$name\" in the look" }
    return [dict get $look colors $name $scheme]
}
# The contrast of two colors, as WCAG 2 counts it.
proc spec::contrast {a b} {
    foreach c [list $a $b] {
        scan $c "#%2x%2x%2x" r g b_
        set l 0
        foreach v [list $r $g $b_] k {0.2126 0.7152 0.0722} {
            set v [expr {$v / 255.0}]
            set l [expr {$l + $k * ($v <= 0.04045 ? $v / 12.92 : pow(($v + 0.055) / 1.055, 2.4))}]
        }
        lappend out $l
    }
    lassign [lsort -real -decreasing $out] x y
    return [expr {($x + 0.05) / ($y + 0.05)}]
}
