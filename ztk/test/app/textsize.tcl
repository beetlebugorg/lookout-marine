# The size of text that a person chose in the system, for the tests.
#
#   textsize SCALE     1.0, or 2.35 for text that is more than twice as large
#
# The driver has no system, so this file makes the text larger as ztk does it: each
# font size of a style and each font of `font create` grows, and a size in a -font
# value stays.

set ::textscale 1.0
set ::sheet ""
# What ztk does with the sheets of the app
rename ztk::style Style
proc ztk::style {verb args} {
    if {$verb eq "add"} { lset args 0 [regsub -all -command {(font-size: )([0-9.]+)px} [lindex $args 0] {apply {{- name size} { return "$name[expr {$size * $::textscale}]px" }}}] }
    uplevel 1 [list Style $verb {*}$args]
}
proc textsize {scale} {
    set ::textscale $scale
    if {$::sheet ne ""} { ztk::style remove $::sheet }
    set f [open [file join $::root app/theme.css]]
    fconfigure $f -encoding utf-8
    set ::sheet [ztk::style add [read $f]]
    close $f
    foreach name [lsearch -all -inline [font names] letters*] {
        font configure $name -size [expr {-round([scan $name letters%d] * $scale)}]
    }
    letters::look
    update
}
# A font that the app makes later has the size of the system too.
rename letters Letters
proc letters {size {weight normal}} {
    set new [expr {"letters$size$weight" ni [font names]}]
    set name [Letters $size $weight]
    if {$new} { font configure $name -size [expr {-round($size * $::textscale)}] }
    return $name
}
