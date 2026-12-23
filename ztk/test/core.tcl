# A stand-in for the core: the commands lookout:: with no GPU and no chart.
#
# A command with no answer is an error, so a test cannot pass by accident when
# the app calls something new.
#
#   core::answer NAME VALUE     lookout::NAME gives VALUE
#   core::does NAME ARGS BODY   lookout::NAME runs BODY
#   core::calls ?PATTERN?       the calls so far, as lists with no "lookout::"
#   core::clear                 forget the calls and the answers

namespace eval lookout {}
namespace eval core {
    variable calls {}
    variable names {}
}

proc core::does {name arguments body} {
    variable names
    if {$name ni $names} { lappend names $name }
    proc ::core::Do_$name $arguments $body
    proc ::lookout::$name {args} [string map [list NAME $name] {
        lappend ::core::calls [list NAME {*}$args]
        ::core::Do_NAME {*}$args
    }]
}

proc core::answer {name value} { does $name args [list return $value] }

proc core::calls {{pattern *}} {
    variable calls
    lsearch -all -inline -glob $calls $pattern
}

proc core::clear {} {
    variable calls {}
    variable names
    foreach n $names { rename ::lookout::$n {}; rename ::core::Do_$n {} }
    set names {}
}
