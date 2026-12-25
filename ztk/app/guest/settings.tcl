# The settings of a plugin. Its manifest names them, and the app draws them.
#
#   guest::Settings ID     writes the rows of its page
#   guest::do::setting     gives one to the plugin, as `guests/lookout.wit` says it
#
# A setting has a `key`, a `label`, a `help`, a `kind`, and a `default`. The kinds:
#
#   number   with `min`, `max`, `step`, and `unit`     switch   1 or 0     text

namespace eval guest {
    # ID -> KEY -> what the person chose
    variable chosen {}
}

proc guest::Setting {id key} {
    variable all
    variable chosen
    foreach s [dict get $all $id settings] {
        if {[dict get $s key] ne $key} continue
        return [expr {[dict exists $chosen $id $key] ? [dict get $chosen $id $key] : [dict get $s default]}]
    }
    return -code error "the manifest has no setting $key"
}

proc guest::Settings {id} {
    variable all
    set list [dict get $all $id settings]
    if {$list eq ""} return
    page::head Settings
    foreach s $list {
        set s [dict merge {help "" unit "" step 1} $s]
        dict with s {
            set value [Setting $id $key]
            switch $kind {
                number { page::step $label $help "$value[expr {$unit eq "deg" ? "°" : $unit eq "" ? "" : " $unit"}]" [list guest::Step $id $key] }
                switch { page::on $label $help $value [list guest::Choose $id $key] }
                text { page::field $label $help $value [list guest::Choose $id $key] {} }
            }
        }
    }
}

proc guest::Step {id key by} {
    variable all
    foreach s [dict get $all $id settings] { if {[dict get $s key] eq $key} break }
    set value [expr {[Setting $id $key] + $by * [dict getdef $s step 1]}]
    Choose $id $key [expr {max([dict get $s min], min([dict get $s max], $value))}]
    page::refresh
}

proc guest::Choose {id key value} {
    variable chosen
    dict set chosen $id $key $value
    Keep
    Tell settings
}

proc guest::do::setting {id key} { return [guest::Setting $id $key] }
proc guest::do::settings-watch {id callback} { guest::Watch $id settings $callback }
