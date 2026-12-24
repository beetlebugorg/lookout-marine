# The page "About": which build this is.

proc about {} {
    page::head "Lookout Marine"
    page::say "Early build. Not for navigation. Always have official charts aboard."
    if {$::start::version ne ""} { page::state Version $::start::version "" off }
    page::state "Chart engine" "" "tile57 [licenses::version [licenses::part tile57]]" off
    page::to Licenses "The parts of this app, and their terms" "" {page::go Licenses}
}
page::define About about
page::section About
