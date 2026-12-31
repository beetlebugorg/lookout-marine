# The settings of a plugin of the app, and its place on the pages "Boat data", "Ships",
# "Alarms", "Display", and "Plugins" (`app/plugins.tcl`).
#
#   guest::Listed          each plugin with its state, its rights, and its settings, for these pages
#   guest::Choose ID KEY VALUE    the person changed one
#   guest::do::setting     gives one to the plugin, as `guests/lookout.wit` says it
#
# A setting of the manifest has a `key`, a `label`, a `help`, a `kind`, a `default`, and a
# `page`: display, vessels, alarms, or connections. A `group` is the head above it.
#
#   number   with `min`, `max`, and `unit`     switch   true or false     text
#   list     its `fields` are the settings of one item, such as one connection. It has the
#            words `add`, `empty`, and `footer`, the most items `max`, the field `switch`
#            that turns an item off, and the `services` that the app looks for

namespace eval guest {
    # ID -> KEY -> what the person chose
    variable chosen {}
}

proc guest::Chosen {id key} {
    variable all
    variable chosen
    if {[dict exists $chosen $id $key]} { return [dict get $chosen $id $key] }
    foreach s [dict get $all $id settings] { if {[dict get $s key] eq $key} { return [dict getdef $s default ""] } }
    return -code error "the manifest has no setting $key"
}

proc guest::Choose {id key value} {
    variable chosen
    variable statuses
    set before [lmap source [dict keys [dict getdef $statuses $id {}]] { if {![Entry $id $source]} continue; set source }]
    dict set chosen $id $key $value
    # An item that went away has nothing to say any more.
    foreach source $before { if {![Entry $id $source]} { dict unset statuses $id $source } }
    Keep
    # A connection that the person switched off takes its position along. Without this the
    # core takes the silence for a lost GPS, and raises an alarm.
    if {[dict getdef $::guest::places $id ""] eq "ready"} { ::lookout::guest call $id changed 0 "" "" }
    Tell settings
}

# The settings that the plugin had with version 1 of the interface. The person has nothing
# to do again after a new version of the app.
proc guest::Inherit {id} {
    variable all
    variable chosen
    if {[dict exists $chosen $id]} return
    set old [::lookout::setup old $id]
    if {$old eq "" || [catch { ztcl::json parse $old } old] || ![string is dict $old]} return
    foreach s [dict get $all $id settings] {
        set key [dict get $s key]
        if {![dict exists $old $key]} continue
        set value [dict get $old $key]
        if {[dict get $s kind] eq "switch"} { set value [string is true -strict $value] }
        if {[dict get $s kind] eq "list"} {
            set value [lmap item $value {
                foreach f [dict get $s fields] {
                    set name [dict get $f key]
                    if {![dict exists $item $name]} { dict set item $name [dict getdef $f default ""] }
                    if {[dict get $f kind] eq "switch"} { dict set item $name [string is true -strict [dict get $item $name]] }
                }
                set item
            }]
        }
        dict set chosen $id $key $value
    }
}

proc guest::Listed {} {
    variable all
    variable stopped
    variable statuses
    variable words
    return [lmap {id p} $all {
        # What it says about itself. A source that is no item of a list comes first.
        set state running
        set detail ""
        set items {}
        if {[dict exists $statuses $id]} {
            dict for {source s} [dict get $statuses $id] {
                lassign $s now text
                if {[Entry $id $source]} { lappend items [dict create id $source state [dict get {starting "" running connected waiting reconnecting stopped unreachable notice connected} $now] detail $text]; continue }
                if {$detail eq "" || $now ne "running"} { set state [string map {waiting starting} $now]; set detail $text }
            }
        }
        if {[dict exists $stopped $id]} { set state stopped; set detail "It had a fault" }
        dict create id $id name [dict get $p name] version [dict get $p version] origin [dict get $p origin] \
            live [expr {![dict exists $stopped $id]}] state $state detail $detail items $items \
            rights [lmap r [dict get $p rights] { dict create id $r about [Words $r $id] on [Allowed $id $r] only {} }] \
            settings [lmap s [dict get $p settings] { Shaped $id $s }]
    }]
}

# 1 when SOURCE is an item of a list of settings
proc guest::Entry {id source} {
    variable all
    foreach s [dict get $all $id settings] {
        if {[dict get $s kind] eq "list"} { foreach i [Chosen $id [dict get $s key]] { if {[dict get $i id] eq $source} { return 1 } } }
    }
    return 0
}

# One setting of a manifest as the pages know it
proc guest::Shaped {id s} {
    set kind [dict get $s kind]
    set new [dict merge {label "" unit "" min 0 max 0 default "" page display group "" optional 0 placeholder "" help ""} $s]
    dict set new about [dict get $new help]
    dict set new section [dict get $new page]
    if {$kind eq "switch"} { dict set new kind toggle }
    if {$id ne ""} { dict set new value [Chosen $id [dict get $s key]] }
    if {$kind eq "list"} {
        set new [dict merge {add Add empty "" footer "" switch "" services {}} $new]
        dict set new fields [lmap f [dict get $s fields] { Shaped "" $f }]
    }
    return $new
}

proc guest::Described {id key} {
    variable all
    foreach s [dict get $all $id settings] { if {[dict get $s key] eq $key} { return $s } }
}
# A switch as the plugin reads it
proc guest::Plain {s value} { expr {[dict get $s kind] eq "switch" ? [string is true -strict $value] : $value} }

proc guest::do::setting {id key} {
    lassign [split $key /] name item field
    if {$field eq ""} { return [guest::Plain [guest::Described $id $name] [guest::Chosen $id $key]] }
    foreach i [guest::Chosen $id $name] {
        if {[dict get $i id] ne $item || ![dict exists $i $field]} continue
        foreach f [dict get [guest::Described $id $name] fields] { if {[dict get $f key] eq $field} { return [guest::Plain $f [dict get $i $field]] } }
        return [dict get $i $field]
    }
    return -code error "there is no $key"
}
proc guest::do::setting-items {id key} { lmap i [guest::Chosen $id $key] { dict get $i id } }
proc guest::do::settings-watch {id callback} { guest::Watch $id settings $callback }
