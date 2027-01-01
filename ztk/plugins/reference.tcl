# Writes the reference of the plugin interface from ../app/guests/lookout.wit:
#     ztk --headless --allow file,channels reference.tcl
# The page is docs/docs/developer-guide/plugins/reference.md. test/app/guide.test checks
# that it is the one of the WIT file.
proc reference {wit} {
    set out {---
title: Plugin reference
---

# Plugin reference

Each command that a plugin in Tcl can call. The comment after a command says what it gives.

- **Words in a command:** a list is a list of Tcl, as in `{38.97 -76.46}`. For yes and no write 1 and 0.
- **A word of a fixed set** stands as it is, such as `danger` for a color. This page names each set before the first command that uses it.
- **Units:** meters, meters per second, degrees from true north, kelvin, and seconds.
- **A failure** gives 0, NaN, an empty text, or the first word of a set. `lookout::last-error` then says why in one sentence.
- **SCRIPT** is what Lookout runs when something happens. Read [Events and values](events.md).

A [plugin in Zig](zig.md) has the same functions. `lookout::layer-line` is `lookout.boat.layerLine` there, and `ztk/app/guests/lookout.wit` has the types. This page is made from that file, so change the file and not the page.

## Short forms

```tcl
lookout::work SCRIPT
lookout::panel SCRIPT
```

The part that always runs, and the panel. Both run after all of `main.tcl`, so a procedure can stand below them.

```tcl
lookout::place                                  ;# LAT LON, or an empty list
```

The position, when it is good enough to act on.

```tcl
lookout::line NAME ?-color COLOR? ?-width POINTS? ?-dash 1? ?-follow 1?
NAME show POINTS
NAME color COLOR
NAME hide
```

One line on the chart as a command of its own.

```tcl
after MS SCRIPT                                 ;# a handle
after cancel HANDLE
```

Runs a script one time. The widgets of a panel are on the page [Panels and the bar](panels.md).

```tcl
lookout::links LIST -line CMD ?OPTION VALUE ...?
lookout::link send ID BYTES                     ;# 1 or 0
lookout::link field ID KEY                      ;# a text
lookout::link count ID ?N?
lookout::link drop ID
```

Keeps the connections of a list in the settings, as [Sources of data](data.md#keeping-the-connections-of-the-person) shows. A plugin has one `lookout::links`. It runs each command with the ID of the connection first:

| Option | What it is |
|---|---|
| `-line CMD` | Runs with ID and LINE, for each whole line |
| `-data CMD` | Runs with ID and BYTES, for each piece as it comes. Give this one or `-line` |
| `-opened CMD`, `-closed CMD` | Run when a connection opens and when it ends |
| `-changed CMD` | Runs when the person changed something in the list, and at the start |
| `-gone CMD` | Runs when the person switched it off, removed it, or changed its address |
| `-note CMD` | Gives words that stand after the rate |
| `-beat CMD` | Runs every 2 seconds, with no ID |
| `-dial CMD` | Runs with ID and SCRIPT, and gives the handle of a connection, such as the one of `lookout::web-socket` |
| `-address KEYS` | The fields that say where it is: `host port` |
| `-counts WORD` | What it counts: `msg` |
| `-none TEXT` | The words for an empty list |

`field` gives a field of the item, such as its name. `count` adds to the rate, which you need only with `-data`. `drop` ends a connection, and Lookout dials it again.
}
    set inside 0
    set words {}
    set block {}
    foreach line [split $wit \n] {
        set line [string trim $line]
        if {[string match "interface *" $line]} { set inside 1; continue }
        if {!$inside} continue
        if {[regexp {^// ---- (.+?) -+$} $line - title]} {
            Flush
            regexp {^([^.]+)\.?\s*(.*)$} $title - name right
            append out "\n## [Heading $name]\n"
            if {$right ne ""} { append out "\n[Right $right]\n" }
        } elseif {[string match "//*" $line]} {
            if {$block ne ""} Flush
            lappend words [string trim [string range $line 2 end]]
        } elseif {$line eq "" || $line eq "\}"} {
            Flush
        } else {
            lappend block [string trimright $line ";"]
        }
    }
    Flush
    return $out
}
proc Flush {} {
    upvar out out words words block block
    # A set of words is a sentence, and a type of a number says nothing in Tcl.
    set sets {}
    set lines {}
    foreach line $block {
        if {[regexp {^enum ([\w-]+) \{ (.*) \}$} $line - name all]} {
            lappend sets "**[string toupper $name]** is [expr {$name eq "ship-field" ? "the place of each number of a ship, in this order:" : "one of"}] [join [lmap w [split $all ,] { string cat ` [string trim $w] ` }] {, }]."
        } elseif {![string match "type *" $line] && ![string match "script:*" $line]} { lappend lines [Command $line] }
    }
    if {$sets ne ""} { append out "\n[join $sets \n\n]\n" }
    if {$lines ne ""} { append out "\n```tcl\n[join $lines \n]\n```\n" }
    set text [string trim [regsub -all {\n\n+} [join [lmap w $words { expr {$w eq "" ? "\n\n" : "$w "} }] ""] "\n\n"]]
    # A name of the interface is code.
    if {$text ne ""} { append out "\n[join [lmap p [split [string map {\n\n \u0001} $text] \u0001] { string trim $p }] \n\n]\n" }
    set words {}
    set block {}
}
# watch: func(paths: list<string>, c: callback) -> handle
# lookout::watch PATHS SCRIPT                     ;# a handle
proc Command {line} {
    if {![regexp {^([\w-]+): func\((.*?)\)(?: -> (.*))?$} $line - name params gives]} { error "no function: $line" }
    set words [list lookout::$name]
    foreach {- param type} [regexp -all -inline {([\w-]+): ([\w-]+(?:<\w+>)?)} $params] {
        # A name with one letter is short for its type.
        lappend words [string toupper [expr {$type eq "callback" ? "script" : [string length $param] == 1 ? $type : $param}]]
    }
    set what [dict getdef {"" "" f64 "a number" s32 "a number" rgba "a number" bool "1 or 0" string "a text" list<f64> "a list of numbers" list<string> "a list" list<u8> "a text" handle "a handle" item "an item"} $gives [string toupper $gives]]
    if {$what eq ""} { return $words }
    return [format "%-48s;# %s" $words $what]
}
proc Heading {name} { return [string trim $name] }
proc Right {text} {
    if {$text eq "No right"} { return "These need no right." }
    regexp {^Rights?: (.*)$} $text - text
    set names [lmap w [split [string map {{, each with its hosts} ""} $text] ,] { string cat ` [string trim $w] ` }]
    return "**[expr {[llength $names] == 1 ? "Right" : "Rights"}]:** [join $names {, }][expr {[string match "*each with its hosts*" $text] ? ". Each one needs its hosts in the manifest" : ""}]."
}
if {[info exists argv0] && [file tail $argv0] eq "reference.tcl"} {
    set here [file dirname [file normalize [info script]]]
    set f [open [file join $here ../app/guests/lookout.wit]]; fconfigure $f -encoding utf-8; set wit [read $f]; close $f
    set f [open [file join $here ../../docs/docs/developer-guide/plugins/reference.md] w]
    fconfigure $f -encoding utf-8 -translation lf
    puts -nonewline $f [reference $wit]
    close $f
    exit
}
