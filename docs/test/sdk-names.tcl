# Is each public name of the plugin SDK on a page?
#
#   ztk --allow exec docs/test/sdk-names.tcl
#
# It reads `pub` at the top of the two files of the SDK, and in their public
# types, and looks for each name in the pages of the SDK and in wire.md. A name
# that starts with `lk` or is below is for the SDK itself.
set root [file dirname [file dirname [file dirname [file normalize [info script]]]]]
set guide [file join $root docs docs developer-guide plugins]

# Name, and why no page needs it.
set inside {
    settings::groupList {the tests of the SDK}
    test_hooks {the tests of the SDK}
}

proc read_file {path} {
    set f [open $path]
    fconfigure $f -encoding utf-8
    try { read $f } finally { close $f }
}

# The public names of a file: {NAME LINE ...}, with `Type.name` for those inside
# of a public type. Tests at the end of a file have types too, but no public ones.
proc names {path} {
    set out {}
    set type ""
    set n 0
    foreach line [split [read_file $path] \n] {
        incr n
        if {[regexp {^(?:pub )?(?:fn|const) (\w+)} $line -> name]} { set type "" }
        if {[regexp {^pub (?:inline )?(?:fn|const) (\w+)(.*)} $line -> name rest]} {
            lappend out $name $n
            if {[regexp {(struct|union\(enum\)|enum) \{$} $rest]} { set type $name }
        } elseif {$type ne "" && [regexp {^    pub (?:fn|const) (\w+)} $line -> name]} {
            lappend out $type.$name $n
        }
    }
    return $out
}

set text ""
foreach page [concat [glob [file join $guide sdk *.md]] [file join $guide wire.md]] {
    append text [read_file $page]
}
set missing 0
set count 0
foreach file {plugins/common/lk2.zig plugins/common/lk.zig} {
    foreach {name line} [names [file join $root $file]] {
        set last [lindex [split $name .] end]
        if {[string match lk* $last] || [dict exists $inside $name]} continue
        incr count
        if {[regexp "\\y$last\\y" $text]} continue
        puts "$file:$line: no page names $name"
        incr missing
    }
}
puts "$count names, $missing on no page"
exit [expr {$missing > 0}]
