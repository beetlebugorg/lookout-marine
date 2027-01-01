# What a plugin in Tcl has beside the functions of the interfaces: the two parts, a line and
# a symbol of the chart as a command, and the words of Tk for the panel.
namespace eval lookout { variable parts {work {} panel {}}; variable made {} }
# A plugin is one file, and this is the one package that it has.
proc package {what name args} {
    if {$what ne "require" || $name ne "lookout"} { return -code error "a plugin has only \"package require lookout\"" }
    return 1.0.0
}

# SCRIPT is the part that always runs, or the panel while it is open. It runs after all of
# main.tcl, so the procs can stand below it.
proc lookout::work {script} { variable parts; dict append parts work $script \n }
proc lookout::panel {script} { variable parts; dict append parts panel $script \n }
proc lookout::Start {part} { variable parts; uplevel #0 [dict get $parts $part] }

# LAT LON, or nothing when the place is unknown or too old to act on
proc lookout::place {} { if {[health-of navigation.position] eq "good"} { position } }

proc lookout::Options {known given} {
    foreach {name value} $given {
        if {![dict exists $known $name]} { return -code error "unknown option \"$name\": it is one of [join [dict keys $known] {, }]" }
        dict set known $name $value
    }
    return $known
}
# NAME is a command then: NAME show POINTS, NAME color COLOR, NAME hide
proc lookout::line {name args} {
    variable made
    dict set made $name [dict create item 0 {*}[Options {-color boat -width 1.5 -dash 0 -follow 0} $args]]
    proc ::$name {what args} "tailcall ::lookout::Line [list $name] \$what {*}\$args"
    return $name
}
proc lookout::Line {name what args} {
    variable made
    set item [dict get $made $name item]
    switch -- $what {
        show {
            lassign $args points
            if {$item} { item-coords-set $item $points; return }
            dict with made $name { set item [layer-line $points ${-color} ${-width} ${-dash}]; if {${-follow}} { item-follow $item 1 } }
        }
        color { dict set made $name -color [lindex $args 0]; if {$item} { item-color $item [lindex $args 0] } }
        hide { if {$item} { item-delete $item; dict set made $name item 0 } }
        default { return -code error "unknown \"$what\": it is show, color, or hide" }
    }
}

proc after {ms args} {
    if {$ms eq "cancel"} { lookout::end [lindex $args 0]; return }
    lookout::timer [expr {$ms / 1000.0}] 0 [concat {*}$args]
}

# ---- The panel: the words of Tk
if {[info commands tk::root] ne ""} {
    namespace eval tk { variable id [dict create . [root]] }
    proc tk::Make {kind path args} {
        variable id
        set up [string range $path 0 [expr {max(0, [string last . $path] - 1)}]]
        if {![dict exists $id $up]} { return -code error "bad window path name \"$path\"" }
        dict set id $path [$kind [dict get $id $up]]
        proc ::$path {what args} "tailcall ::tk::Do [list $path] \$what {*}\$args"
        $path configure {*}$args
        return $path
    }
    proc tk::Do {path what args} {
        variable id
        set w [dict get $id $path]
        switch -- $what {
            configure { foreach {name value} $args { Set $w $path $name $value } }
            cget { get-str $w [string range [lindex $args 0] 1 end] }
            insert { entry-insert $w {*}$args }
            get { entry-get $w }
            default { return -code error "a widget of a plugin has no \"$what\"" }
        }
    }
    proc tk::Set {w path name value} {
        switch -- $name {
            -command { on-command $w $value }
            -textvariable {
                upvar #0 $value v
                if {![info exists v]} { set v "" }
                set-str $w text $v
                trace add variable v write [list ::tk::Show $path $value]
            }
            default { set-str $w [string range $name 1 end] $value }
        }
    }
    proc tk::Show {path name args} { upvar #0 $name v; $path configure -text $v }
    foreach kind {frame label button entry checkbutton radiobutton scale listbox canvas} {
        proc ::$kind {path args} "tailcall ::tk::Make $kind \$path {*}\$args"
    }
    rename tk::pack tk::Pack
    proc pack {args} {
        set paths [lsearch -all -inline $args .*]
        set o [lookout::Options {-side top -fill none -expand 0 -padx 0 -pady 0} [lrange $args [llength $paths] end]]
        foreach p $paths { tk::Pack [dict get $::tk::id $p] {*}[dict values $o] }
    }
    proc destroy {args} { foreach p $args { tk::destroy [dict get $::tk::id $p]; dict unset ::tk::id $p; rename ::$p {} } }
    proc bind {path event script} { tk::bind-sequence [dict get $::tk::id $path] $event $script 0 }
}
