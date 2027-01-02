# The page "About": which build this is.

proc about {} {
    page::head "Lookout Marine"
    page::say "Not for navigation. Lookout is a prototype, not a certified navigation system. Always carry official charts."
    if {$::start::version ne ""} { page::state Version $::start::version "" none }
    page::state "Chart engine" "" "tile57 [licenses::version [licenses::part tile57]]" none
    page::to Licenses "The parts of Lookout and their licenses" "" {page::go Licenses}
}
page::define About about
page::section About "" notice
