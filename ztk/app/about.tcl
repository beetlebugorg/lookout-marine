# The page "About": which build this is.

proc about {} {
    page::head "Lookout Marine"
    page::say "Early build. Not for navigation. Always have official charts aboard."
    if {$::start::version ne ""} { page::state Version $::start::version "" off }
}
page::define About about
page::section About
