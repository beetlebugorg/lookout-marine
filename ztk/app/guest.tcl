# The panel of a plugin: a page of the app, with the drawing of the plugin in it.
#
#   guest::offer PLUGIN MODULE     a plugin with a panel. PLUGIN is its NAME.json as a
#                                  dict, and MODULE the bytes of its WebAssembly module
#   guest::open ID                 opens its page. The first time it asks for its rights
#   guest::Rows                    a row for each one, for the page "Plugins"
#   guest::allow ID RIGHT ?BOOL?   what the person said about a right
#   guest::bar ID                  what the plugin gave the bar: {NAME WORDS HEALTH}
#
# The app writes the name of the plugin at the top of the page, and the plugin has only
# the frame below. It runs in an interpreter of its own, while its page is open. The
# sandbox of ztk leaves it the widgets and the functions of `guests/lookout.wit`. Each of
# these is a proc guest::do::NAME here, and `rights` says which right it needs.

namespace eval guest {
    variable home [file dirname [file normalize [info script]]]
    # ID -> {name wit ...}: the plugins, and what the person allows each one
    variable all {}
    variable allowed {}
    # The open ones: ID -> its interpreter, and ID -> {HANDLE {KIND CALLBACK PATHS} ...}
    variable running {}
    variable watches {}
    variable next 0
    # What each plugin gave the bar, and why one stopped
    variable bars {}
    variable stopped {}
    # A function that is not here needs no right.
    variable rights {
        value read-boat age read-boat health-of read-boat watch read-boat position read-boat
        bar panel
    }
    # ID -> the values that it reads, as the keys of a dict
    variable read {}
    # What the person reads for each right
    variable words {
        read-boat "Read your instruments: position, heading, depth, wind"
        write-boat "Give values to the boat"
        read-ships "Read the ships around you"
        write-ships "Add ships"
        draw "Draw on the chart"
        panel "Show its own panel, and a number in the bar"
        alarm "Raise alarms"
        store "Keep its own data"
        files "Read a file that you open for it"
    }
    # How much one call of the module may work: about a tenth of a second.
    variable compute 50000000
    # NAME of a unit: the factor from the unit of the boat, the format, and the words
    variable units {
        none {1 %.1f ""} meters {1 %.1f " m"} meters-per-second {1.9438445 %.1f " kn"}
        degrees {1 %03.0f "°"} kelvin {1 %.1f " °C"} seconds {1 %.0f " s"} percent {1 %.0f " %"}
    }
    # The colors of guests/lookout.wit, and those of theme.css, by day and by night
    variable shades {
        card {--card} ink {--ink} soft {--soft} line {--line} accent {--go} warn {--warn} bad {--badtext}
    }
}

page::define Panel guest::Page guest::Name
page::define Allow guest::Question guest::Name
page::define Rights guest::Rights guest::Name

proc guest::offer {plugin module} {
    variable all
    set id [dict get $plugin id]
    dict set all $id [dict merge {panel {height 300} rights {}} $plugin [list module $module]]
}
proc guest::open {id} { page::open [Where $id] $id }
proc guest::allow {id right {on 1}} { variable allowed; dict set allowed $id $right $on }
proc guest::bar {id} { variable bars; if {[dict exists $bars $id]} { dict get $bars $id } }
proc guest::Name {id} { variable all; dict get $all $id name }

# ---- What it may do

proc guest::Rows {} {
    variable all
    if {$all eq ""} return
    page::head "With a panel"
    dict for {id plugin} $all { page::to [dict get $plugin name] "" "" [list guest::Go $id] }
    page::head "On the chart, and with the instruments"
}
proc guest::Go {id} { page::go [Where $id] $id }

# The page of a plugin: its panel, or the question when the person did not answer for
# each right that it wants. A new version can want one more.
proc guest::Where {id} {
    variable all
    variable allowed
    foreach right [dict get $all $id rights] { if {![dict exists $allowed $id $right]} { return Allow } }
    return Panel
}

proc guest::Words {right} {
    variable words
    if {[dict exists $words $right]} { return [dict get $words $right] }
    return "Something that this version of the app does not know: $right"
}

proc guest::Question {id} {
    variable all
    page::head "It wants to"
    if {[dict get $all $id rights] eq ""} { page::say "It asks for nothing." }
    foreach right [dict get $all $id rights] { page::state [Words $right] "" "" none }
    page::say "It cannot read your files, and it reaches no other app. You can switch each of these off later."
    page::buttons [list {Cancel page::back} [list Allow [list guest::Answer $id] main]]
}
proc guest::Answer {id} {
    variable all
    foreach right [dict get $all $id rights] { allow $id $right }
    Keep
    page::back
    Go $id
}

proc guest::Rights {id} {
    variable all
    variable allowed
    page::head "What it may do"
    foreach right [dict get $all $id rights] { page::on [Words $right] "" [dict get $allowed $id $right] [list guest::Switch $id $right] }
}
proc guest::Switch {id right on} { allow $id $right $on; Keep; page::refresh }

proc guest::Keep {} { variable allowed; ::lookout::setup guests $allowed }

# ---- The page

proc guest::Page {id} {
    variable all
    variable stopped
    if {[dict exists $stopped $id]} {
        page::state "[Name $id] had a fault" "It stopped, and the rest of the app goes on." Off bad
        page::buttons [list [list "Start it again" [list guest::Again $id] main]]
        return
    }
    lassign [page::own [list panel $id]] w new
    if {[dict get $all $id rights] ne ""} { page::to "What it may do" "" "" [list page::go Rights $id] }
    if {!$new} return
    frame $w.in -container 1 -height [dict get $all $id panel height]
    grid $w.in -sticky ew -padx 12
    grid columnconfigure $w 0 -weight 1
    bind $w.in <Destroy> [list guest::Stop $id]
    # The frame needs its size first, as the plugin draws into it.
    after idle [list guest::Start $id $w.in]
}

proc guest::Again {id} { variable stopped; dict unset stopped $id; page::refresh Panel }

# ---- The plugin

proc guest::Start {id w} {
    variable all
    variable running
    variable watches
    variable compute
    variable next
    if {![winfo exists $w]} return
    set p guest[incr next]
    interp create $p
    dict set running $id $p
    dict set watches $id {}
    if {[catch {
        interp bgerror $p [list guest::Fault $id]
        interp alias $p guest::Fault {} guest::Fault
        $p eval [list set argv [list -use [winfo id $w]]]
        load {} Tk $p
        # The page goes on under the plugin.
        $p eval [list ztk::style add "$::guest::theme\n:root, :root.night { background: var(--card); }"]
        Look $id
        interp alias $p lookout {} guest::Call $id
        $p eval [list ztk::wasm::run -sandbox 1 -compute $compute -interface [list [Wit] lookout] -data [dict get $all $id module]]
    } why]} { Fault $id $why {} }
}

proc guest::Stop {id} {
    variable running
    variable watches
    if {![dict exists $running $id]} return
    set p [dict get $running $id]
    dict unset running $id
    dict unset watches $id
    # The plugin can be in the middle of a call when its page goes.
    after idle [list interp delete $p]
}

# An error that the plugin did not catch, such as an endless loop. The app goes on.
proc guest::Fault {id why options} {
    variable running
    variable stopped
    if {![dict exists $running $id]} return
    puts stderr "plugin $id: $why"
    dict set stopped $id $why
    after idle page::refresh Panel
}

# The text of the interface. It is one file, for this app and for who writes a plugin.
proc guest::Wit {} {
    variable wit
    if {![info exists wit]} { set wit [Read [file join $::guest::home guests lookout.wit]] }
    return $wit
}
proc guest::Read {path} { set f [::open $path]; fconfigure $f -encoding utf-8; set text [read $f]; close $f; return $text }

# ---- What a plugin asks

# One call of a function of lookout.wit. An error goes back to the plugin, which gets it
# from `last-error`.
proc guest::Call {id name args} {
    variable rights
    variable allowed
    if {[dict exists $rights $name]} {
        set right [dict get $rights $name]
        if {![dict exists $allowed $id $right] || ![dict get $allowed $id $right]} { return -code error "it has no right to $right" }
    }
    if {[info procs ::guest::do::$name] eq ""} { return -code error "this version of the app has no $name" }
    return [do::$name $id {*}$args]
}

namespace eval guest::do {}

proc guest::do::value {id path} {
    set v [guest::Value $id $path]
    if {[dict exists $v value]} { return [dict get $v value] }
    return NaN
}
proc guest::do::age {id path} {
    set v [guest::Value $id $path]
    if {[dict exists $v age]} { return [dict get $v age] }
    return NaN
}
proc guest::do::health-of {id path} { dict get {live good lost old none none} [dict get [guest::Value $id $path] state] }
# The app has 128 places for the values that somebody reads, and it gives none back.
# So one plugin gets 32 of them.
proc guest::Value {id path} {
    variable read
    if {![dict exists $read $id $path]} {
        if {[dict exists $read $id] && [dict size [dict get $read $id]] >= 32} { return -code error "a plugin reads 32 values at most" }
        dict set read $id $path 1
    }
    return [lindex [::lookout::boat value $path] 0]
}

proc guest::do::position {id} {
    set p [::lookout::boat position]
    if {[dict get $p state] ne "live"} { return -code error "the boat has no position" }
    return [list [dict get $p lat] [dict get $p lon]]
}

proc guest::do::watch {id paths callback} { guest::Watch $id boat $callback $paths }
proc guest::do::look-watch {id callback} { guest::Watch $id look $callback }
proc guest::do::end {id handle} { variable ::guest::watches; dict unset watches $id $handle }

proc guest::Watch {id kind callback {paths ""}} {
    variable watches
    variable next
    dict set watches $id [incr next] [list $kind $callback $paths]
    # The first question for a path starts it in the core.
    foreach path $paths { Value $id $path }
    return $next
}

# Tells each open plugin of a thing that happened.
proc guest::Tell {kind} {
    variable running
    variable watches
    dict for {id p} $running {
        dict for {handle watch} [dict get $watches $id] {
            if {[lindex $watch 0] eq $kind} { $p eval [list ztk::wasm::event [lindex $watch 1]] }
        }
    }
}

proc guest::do::bar {id name value unit health} {
    variable ::guest::bars
    dict set bars $id [list $name [expr {$health eq "none" ? "" : [in-words $id $value $unit]}] $health]
}

proc guest::do::in-words {id value unit} {
    if {$value != $value} { return "" }
    lassign [dict get $::guest::units $unit] factor format words
    if {$unit eq "meters" && [::lookout::mariner get depth-unit] eq "feet"} { set factor [expr {1 / 0.3048}]; set words " ft" }
    if {$unit eq "degrees"} { set value [expr {round($value) % 360}] }
    if {$unit eq "kelvin"} { set value [expr {$value - 273.15}] }
    return [format $format [expr {$value * $factor}]]$words
}

proc guest::do::color-of {id shade} {
    scan [guest::Shade $shade] #%2x%2x%2x r g b
    # The module has 32 bits with a sign.
    set n [expr {$r << 24 | $g << 16 | $b << 8 | 255}]
    return [expr {$n >= 1 << 31 ? $n - (1 << 32) : $n}]
}

# ---- The look

set guest::theme [guest::Read [file join $guest::home theme.css]]

# The token of a shade, from the part of theme.css for the day or the night.
proc guest::Shade {shade} {
    variable theme
    variable shades
    set token [dict get $shades $shade]
    set from [expr {$::screen::night ? [string first ":root.night \{" $theme] : 0}]
    if {![regexp -start $from -- "$token: (#\[0-9a-f\]{6})" $theme -> color]} { return -code error "theme.css has no $token" }
    return $color
}

# A plugin at night is dark too: its window has the class of the window of the app.
proc guest::Look {id} {
    variable running
    [dict get $running $id] eval [list ztk::class . [expr {$::screen::night ? "add" : "remove"}] night]
}
proc guest::Looks {} { variable running; foreach id [dict keys $running] { Look $id }; Tell look }

# The start: NAME.json and NAME.wasm in the folder `guests` are a plugin with a panel.
proc guest::Begin {} {
    variable home
    variable allowed
    # A text that is no dict is one of a later version: the person answers again.
    set text [::lookout::setup guests]
    set allowed [expr {[string is dict $text] ? $text : ""}]
    foreach file [lsort [glob -nocomplain -directory [file join $home guests] *.json]] {
        if {[catch {
            set plugin [ztcl::json parse [Read $file]]
            set f [::open [file rootname $file].wasm rb]
            set module [read $f]
            close $f
            offer $plugin $module
        } why]} { puts stderr "plugin [file tail $file]: $why" }
    }
    Listen
}

proc guest::Listen {} {
    app::on . <<LookoutBoat>> {guest::Tell boat}
    app::on . <<LookoutMariner>> guest::Looks
}
