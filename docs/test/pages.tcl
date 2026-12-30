# Checks each example and each name on the pages against the source, so that no
# page tells of a thing that is gone:
#
#     ztk --allow exec docs/test/pages.tcl ?PAGE ...?
#     ztk --allow exec docs/test/pages.tcl -run PAGE ?CHART.pmtiles?
#
# With no display, set ZTK_HEADLESS=1. `tclsh` runs it too. The listings need Zig.
# It prints a line for each fault, PAGE:LINE and what is wrong, and ends with an
# error when there is one.
#
#   zig     A listing compiles as a plugin. One that is a part of a plugin gets
#           the imports, the usual inputs, and a `draw` around lines from inside
#           of a function. For more, a comment right before it says what stands
#           around it, with HERE for the place of the listing:
#               <!-- around: fn parse(_: []const u8) ?Fix { return null; } HERE -->
#   json    It is JSON. "..." and a // comment may stand in it.
#   sh      Each `zig build STEP`, each -D option, and each file of the
#           repository that a command starts is there.
#   names   Each `lookout_NAME`, LOOKOUT_NAME, and `lk.NAME`, and each path of
#           the repository, is in the source.
#   app     Each **Name** of the user guide that a person can press or read
#           stands in the app, in capitals or not. A number in it can be any. A
#           stressed sentence with its full stop is no name.
#
# A page can name a thing that is not there on purpose, such as the plugin that
# a reader makes, or stress words that are no name. A comment on the page says
# so, with a semicolon between two of them: <!-- not here: ONE; ANOTHER -->
#
# With -run, the page is walked as a reader does it, in this repository and with
# an empty home folder. A comment right before a listing says what to do:
#
#   <!-- file: PATH -->    Write the listing to this file, which must not be
#                          there yet. It goes away after the walk.
#   <!-- run -->           Run the commands. One that fails is a fault.
#   <!-- prints -->        The last run printed each of these lines, in this
#                          order. A number can be any, "..." stands for any
#                          lines or the rest of one.
#
# CHART stands where the pages say that a chart is: ~/Charts/chart.pmtiles.

set root [file dirname [file dirname [file dirname [file normalize [info script]]]]]
cd $root

proc read_file {path} { set c [open $path]; fconfigure $c -encoding utf-8; set t [read $c]; close $c; return $t }
proc write_file {path text} { set c [open $path w]; fconfigure $c -encoding utf-8; puts -nonewline $c $text; close $c }

fconfigure stdout -encoding utf-8
set faults 0
proc fault {page line text} { incr ::faults; puts "$page:$line: $text" }
proc finish {} { if {$::faults} { error "a page and the source do not agree" "" } }

# ---- the source that the names are looked up in ----

set files {}
foreach f [split [exec git ls-files] \n] { dict set files $f 1 }
proc source_text {} {
    if {![info exists ::source]} {
        set ::source ""
        foreach f [dict keys $::files] {
            if {[string match docs/* $f] || [string match *.md $f] || ![file exists $f]} continue
            if {[lsearch -exact {.zig .h .c .m .tcl .py .sh .yml .zon .json .swift .java .kt .cs .cpp .xaml .txt} [file extension $f]] < 0} continue
            append ::source [read_file $f] \n
        }
    }
    return $::source
}
proc known {word} {
    if {![info exists ::known($word)]} { set ::known($word) [expr {[string first $word [source_text]] >= 0}] }
    return $::known($word)
}
# A folder counts by the files in it. The pages of the app name a file from ztk/,
# a word in capitals such as NAME can be any, and the packages come with a build.
proc is_path {path} {
    set path [string trimright $path /]
    if {[string match *zig-pkg/* $path/]} { return 1 }
    regsub -all {\m[A-Z]{2,}\M} $path * like
    foreach p [list $path ztk/$path] { if {[dict exists $::files $p]} { return 1 } }
    foreach p [list $path $like ztk/$path] {
        foreach f [dict keys $::files] { if {[string match $p/* $f] || [string match $p $f]} { return 1 } }
    }
    # A picture that the reader makes: its folder is there.
    return [expr {$like ne $path && [string match "*\\**" [file tail $like]] && [file isdirectory [file dirname $path]]}]
}

# The steps and the options that a build.zig names, and those of Zig itself.
proc build_names {dir} {
    if {![info exists ::build($dir)]} {
        set ::build($dir) {install uninstall -Dtarget -Dcpu -Doptimize}
        set text [read_file $dir/build.zig]
        foreach {- name} [regexp -all -inline {\.step\("([^"]+)"} $text] { lappend ::build($dir) $name }
        foreach {- name} [regexp -all -inline {\.option\([^"]*?"([^"]+)"} $text] { lappend ::build($dir) -D$name }
    }
    return $::build($dir)
}

# ---- one page ----

# The parts of a page: {kind line text around} with the kind "prose", or the
# language of a listing.
proc parts {body} {
    set out {}; set kind prose; set at 1; set text ""; set around {}; set n 0; set indent ""
    foreach line [split $body \n] {
        incr n
        if {$kind eq "prose"} {
            if {[regexp {^( *)```(\S*)} $line -> indent lang]} {
                lappend out [list prose $at $text {}]
                set around [around_of $text]
                set kind [expr {$lang eq "" ? "plain" : $lang}]; set at [expr {$n + 1}]; set text ""
                continue
            }
        } elseif {[string trim $line] eq "```"} {
            lappend out [list $kind $at $text $around]
            set kind prose; set at [expr {$n + 1}]; set text ""
            continue
        } elseif {[string first $indent $line] == 0} {
            set line [string range $line [string length $indent] end]
        }
        append text $line \n
    }
    lappend out [list $kind $at $text {}]
    return $out
}
# The comment right before a listing: {place text}.
proc around_of {text} {
    if {[regexp {<!-- (around|file): ((?:[^-]|-(?!->))*)-->\s*$} $text -> place code]} { return [list $place $code] }
    if {[regexp {<!-- (run|prints) -->\s*$} $text -> place]} { return [list $place ""] }
    return {}
}

proc check_names {page line text allowed} {
    set n $line
    foreach row [split $text \n] {
        foreach word [regexp -all -inline {\m(?:lookout_[a-z0-9_]+|LOOKOUT_[A-Z0-9_]+)\M} $row] {
            if {$word ni $allowed && ![known $word]} { fault $page $n "$word is not in the source" }
        }
        foreach {- path} [regexp -all -inline {(?:^|[\s`("'=])((?:src|include|plugins|tools|scripts|test|ztk|docs|apple|linux|windows|android|vendor)/[A-Za-z0-9_./*-]*[A-Za-z0-9_/*])} $row] {
            if {$path in $allowed || [string match */build* $path] || [string match */zig-out* $path]} continue
            if {![is_path $path]} { fault $page $n "$path is not in the repository" }
        }
        incr n
    }
}

proc check_shell {page line text allowed} {
    regsub -all {\\\n} $text " " joined
    # The lines keep their count: a joined one counts for each of its lines.
    set n $line; set dir .
    foreach row [split [string map [list "\\\n" "\u0001"] $text] \n] {
        set lines [expr {1 + [regexp -all "\u0001" $row]}]
        set row [string map [list "\u0001" " "] $row]
        regsub {(^|\s)#.*} $row "" row
        regexp {^\s*cd\s+(\S+)} $row -> dir
        foreach {- args} [regexp -all -inline {\mzig build(?=\s|$)([^|&;>]*)} $row] {
            set where [expr {[file exists $dir/build.zig] ? $dir : "."}]
            foreach arg $args {
                if {$arg eq "--"} break
                if {![regexp {^(-D[a-z0-9_-]+|[a-z][a-z0-9-]*$)} $arg name] || $name in $allowed} continue
                if {$name ni [build_names $where]} { fault $page $n "zig build has no [expr {[string match -D* $name] ? "option" : "step"}] $name" }
            }
        }
        incr n $lines
    }
}

proc check_json {page line text} {
    regsub -all -line {^\s*//.*$} $text "" text
    regsub -all {,?\s*(?:\.\.\.|\u2026)\s*,?} $text "" text
    set text [string trim $text]
    # One field of an object, as {"field": VALUE} without the braces.
    if {[regexp {\A"[^"]*"\s*:} $text]} { set text "\{$text\}" }
    if {$text eq "" || [json_end $text 0] == [string length $text]} return
    # More than one value, each on its own lines, is fine too.
    set i 0; set n [string length $text]
    while {$i < $n} {
        set j [json_end $text $i]
        if {$j < 0} { fault $page $line "this is no JSON, from: [string range $text $i [expr {$i + 40}]]"; return }
        set i $j
        while {$i < $n && [string is space [string index $text $i]]} { incr i }
    }
}
# Where the JSON value from `i` on ends, or -1.
proc json_end {t i} {
    regexp -indices -start $i {\A\s*} $t w; set i [expr {[lindex $w 1] + 1}]
    set c [string index $t $i]
    if {$c eq "\{" || $c eq "\["} {
        set close [expr {$c eq "\{" ? "\}" : "\]"}]
        incr i
        if {[regexp -indices -start $i "\\A\\s*\\$close" $t w]} { return [expr {[lindex $w 1] + 1}] }
        while 1 {
            if {$c eq "\{"} {
                if {![regexp -indices -start $i {\A\s*"(?:[^"\\]|\\.)*"\s*:} $t w]} { return -1 }
                set i [expr {[lindex $w 1] + 1}]
            }
            set i [json_end $t $i]
            if {$i < 0} { return -1 }
            if {[regexp -indices -start $i {\A\s*,} $t w]} { set i [expr {[lindex $w 1] + 1}]; continue }
            if {[regexp -indices -start $i "\\A\\s*\\$close" $t w]} { return [expr {[lindex $w 1] + 1}] }
            return -1
        }
    }
    if {[regexp -indices -start $i {\A(?:"(?:[^"\\]|\\.)*"|-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?|true|false|null)} $t w]} { return [expr {[lindex $w 1] + 1}] }
    return -1
}

# ---- the listings in Zig ----

# What the listings of the pages read most.
set inputs {
pub const inputs = struct {
    pub const boat = lk.subscribePosition("navigation.position", .{});
    pub const twd = lk.subscribeNumber("environment.wind.directionTrue", .{ .label = "wind" });
    pub const depth = lk.subscribeNumber("environment.depth.belowTransducer", .{ .optional = true });
    pub const traffic = lk.subscribeAis(.{});
};
}
set listings {}
proc add_listing {page line text around} {
    lassign $around place code
    if {$place ne "around"} { set code HERE }
    # Lines from inside of a function: none of them begins a declaration.
    if {![string match "*\{*HERE*" $code] && ![regexp -line {^(?:pub |fn |test "|comptime |const \w+ = (?:struct|@import))} $text]} {
        set text "pub fn draw(c: *lk.Chart) void \{\n    _ = c;\n$text\}\n"
        if {[regexp {\mc\.} $text]} { set text [string map [list "    _ = c;\n" ""] $text] }
    }
    set at [string first HERE $code]
    set all [string replace $code $at [expr {$at + 3}] "\n$text"]
    # One of the interface 1.0.0 brings its imports, and `kit` starts it.
    if {[regexp {@import\("kit"\)} $all]} { lappend ::listings [list $page $line $all]; return }
    if {[regexp {\minputs\.} $all] && ![regexp {const inputs\M} $all]} { append all $::inputs }
    # A listing with no import gets those of the page "Build your first plugin".
    if {![regexp {@import\("lk2"\)} $all]} { set all "const lk = @import(\"lk2\");\n$all" }
    if {[string first "@import(\"std\")" $all] < 0 && [regexp {\mstd\.} $all]} { set all "const std = @import(\"std\");\n$all" }
    if {![regexp {lk\.plugin\(} $all] && ![regexp -line {^test "} $all]} { append all "\ncomptime \{ lk.plugin(@This()); \}\n" }
    lappend ::listings [list $page $line $all]
}
proc compile_listings {} {
    if {![llength $::listings]} return
    set dir [file join [expr {[info exists ::env(TMPDIR)] ? $::env(TMPDIR) : "/tmp"}] pages-[pid]]
    file mkdir $dir
    # A listing with a test of its settings reads the file that a plugin has.
    write_file $dir/manifest.json "{\"settings\": {\"groups\": []}}\n"
    set script "cd '$::root'\n"; set n 0
    foreach one $::listings {
        incr n
        lassign $one page line text
        write_file $dir/$n.zig $text
        # Each call of the page is checked, also one that nothing calls.
        set how "zig build-exe -target wasm32-freestanding -Osmall -fno-entry -rdynamic -fno-emit-bin"
        if {[regexp -line {^test "} $text]} { set how "zig test --test-no-exec -fno-emit-bin" }
        append script "$how --dep lk2 --dep kit -Mroot='$dir/$n.zig' -Mlk2=plugins/common/lk2.zig --dep lk2=nav -Mkit=ztk/plugins/kit/kit.zig -Mnav=plugins/common/nav.zig > '$dir/$n.out' 2>&1; echo \$? > '$dir/$n.code' &\n"
        if {$n % 4 == 0} { append script "wait\n" }
    }
    append script "wait\n"
    write_file $dir/all.sh $script
    exec sh $dir/all.sh
    set n 0
    foreach one $::listings {
        incr n
        lassign $one page line text
        if {[string trim [read_file $dir/$n.code]] eq "0"} continue
        set what [read_file $dir/$n.out]
        if {![regexp -line {error: .*$} $what first]} { set first "Zig ended with [string trim [read_file $dir/$n.code]]" }
        fault $page $line "the listing does not compile: $first"
    }
    puts "[llength $::listings] listings compiled"
    file delete -force $dir
}

# ---- the names in the app ----

proc app_text {} {
    if {![info exists ::app]} {
        set ::app ""
        foreach f [dict keys $::files] {
            if {![file exists $f]} continue
            if {[string match ztk/app/* $f] && [file extension $f] eq ".tcl"} { append ::app [read_file $f] \n }
            if {[string match plugins/* $f] && [file extension $f] in {.json .zig}} { append ::app [read_file $f] \n }
            # The words at the outline of a better chart are in the core.
            if {$f eq "src/waiting.zig"} { append ::app [read_file $f] \n }
            # The core has the words of its own alarms.
            if {$f eq "src/root.zig"} { append ::app [join [regexp -all -inline {\.title = "[^"]*"} [read_file $f]] \n] \n }
        }
        # The app puts a count and its noun together: "Get [Count $n {new edition}]"
        # is "Get 3 new editions" on the screen.
        regsub -all {\[(?:charts::)?Count (?:\$\w+|\[[^]]*\]) (?:\{([^\}]*)\}|(\w+))\]} $::app {2 \1\2s} ::app
        set ::app [string tolower $::app]
    }
    return $::app
}

proc in_app {name} {
    # A number can be any: the app has "Zoomed in ×$times past the survey".
    regsub -all {[][{}()*+?.\\^$|]} $name {\\&} like
    regsub -all {\d+(?:\\.\d+)?} $like {[^"\n]{1,60}} like
    if {$like eq $name} { return [expr {[string first [string tolower $name] [app_text]] >= 0}] }
    return [regexp -nocase -- $like [app_text]]
}

proc check_page {page} {
    set body [read_file $page]
    set allowed {}
    foreach {- words} [regexp -all -inline {<!-- not here: ((?:[^-]|-(?!->))*)-->} $body] {
        foreach w [split $words ";"] { lappend allowed [join $w] }
    }
    set guide [string match */user-guide/* $page]
    foreach part [parts $body] {
        lassign $part kind line text around
        check_names $page $line $text $allowed
        switch -- $kind {
            prose {
                if {!$guide} continue
                foreach {- place} [regexp -all -inline -indices {\*\*([^*]+)\*\*} $text] {
                    lassign $place from to
                    # "**No boat.** The gateway sends ..." begins a part, and
                    # "**A filled diamond** is ..." tells what a picture means.
                    if {[string index $text $to] in {. ,} || [regexp {^An? } [string range $text $from $to]]} continue
                    regsub -all {\s+} [string trimright [string range $text $from $to] ": \n"] " " name
                    if {$name in $allowed || [in_app $name]} continue
                    fault $page [expr {$line + [regexp -all \n [string range $text 0 $from]]}] "the app has no words \"$name\""
                }
            }
            sh - bash - console { check_shell $page $line $text $allowed }
            json { check_json $page $line $text }
            zig { add_listing $page $line $text $around }
        }
    }
}

# ---- a walk ----

# A line of a page as a pattern: a number can be any, and "..." the rest.
proc line_like {line} {
    regsub -all {[][{}()*+?\\^$|]} [string trim $line] {\\&} like
    regsub -all {\.\.\.} $like "\u0001" like
    regsub -all {\.} $like {\\.} like
    regsub -all -- {-?\d+(?:\\\.\d+)?} $like {-?\d+(?:\.\d+)?} like
    regsub -all {\s+} $like {\s+} like
    return [string map [list "\u0001" ".*"] $like]
}
set made {}
proc walk {page chart} {
    set home [file join [expr {[info exists ::env(TMPDIR)] ? $::env(TMPDIR) : "/tmp"}] walk-[pid]]
    file mkdir $home/Charts
    if {$chart ne ""} { file copy [file normalize $chart] $home/Charts/chart.pmtiles }
    global made
    set out ""; set runs 0
    foreach part [parts [read_file $page]] {
        lassign $part kind line text around
        lassign $around what path
        set path [string trim $path]
        switch -- $what {
            file {
                if {[file exists $path]} { fault $page $line "$path is there already, so nothing is written"; break }
                if {![file isdirectory [file dirname $path]]} { file mkdir [file dirname $path]; lappend made [file dirname $path] }
                lappend made $path
                write_file $path $text
            }
            run {
                incr runs
                puts "$page:$line: [lindex [split [string trim $text] \n] 0]"
                write_file $home/run.sh "set -e\n$text"
                set start [clock seconds]
                # The global cache of Zig stays the one of this computer.
                set cache [expr {[info exists ::env(ZIG_GLOBAL_CACHE_DIR)] ? $::env(ZIG_GLOBAL_CACHE_DIR) : "$::env(HOME)/.cache/zig"}]
                set bad [catch {exec env HOME=$home ZIG_GLOBAL_CACHE_DIR=$cache sh $home/run.sh > $home/out 2>@1}]
                set out [read_file $home/out]
                puts "    [expr {[clock seconds] - $start}] s"
                if {$bad} { fault $page $line "a command fails: [string range [string trim $out] end-600 end]"; break }
            }
            prints {
                set rows [split $out \n]; set at 0; incr line -1
                foreach want [split [string trimright $text] \n] {
                    incr line
                    if {[string trim $want] in {"" ...}} continue
                    set i $at
                    while {$i < [llength $rows] && ![regexp -- "^\\s*[line_like $want]\\s*\$" [lindex $rows $i]]} { incr i }
                    if {$i == [llength $rows]} { fault $page $line "the run does not print, or not in this order: $want" } else { set at [expr {$i + 1}] }
                }
            }
        }
    }
    file delete -force $home
    puts "$page: $runs runs, $::faults faults"
}

if {[lindex $argv 0] eq "-run"} {
    try { walk [lindex $argv 1] [lindex $argv 2] } finally { foreach f [lreverse $made] { catch {file delete $f} } }
} else {
    set pages $argv
    if {![llength $pages]} {
        foreach f [dict keys $files] { if {[string match docs/docs/*.md $f] || $f eq "README.md"} { lappend pages $f } }
    }
    foreach page $pages { check_page $page }
    compile_listings
    puts "[llength $pages] pages, $faults faults"
}
finish
