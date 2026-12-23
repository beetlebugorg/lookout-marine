# Opens a chart from a file. The core draws a prepared chart (.pmtiles). Of
# each other file it makes one first, see library/ready.tcl.
#
#   chart::choose            asks for the files
#   chart::open PATHS        opens them and shows all of the chart

namespace eval chart {
    variable fitting 0
    # The prepared charts that a person opened as files
    variable loose {}
    # All charts, the view before the new ones came into view, the view of
    # them, and the end of the wait for it
    variable all {}
    variable from {}
    variable place {}
    variable late {}
}

proc chart::choose {} {
    set files [tk_getOpenFile -title "Open a chart" -multiple 1 -filetypes {{"Charts" {.000 .zip .pmtiles .kap}} {"All files" *}}]
    if {$files ne ""} { destroy .note; open $files }
}

proc chart::open {files} {
    variable loose
    set new {}
    foreach f $files {
        if {[string tolower [file extension $f]] eq ".pmtiles"} { lappend new $f } else { ready::prepare $f }
    }
    if {$new eq ""} return
    set loose $new
    Show $new
}

# Draws these prepared charts, and shows all of them. With NEW it shows only
# those: they open alone, and the others come behind them.
proc chart::Show {paths {new {}}} {
    variable fitting 1
    variable all [expr {$new ne "" && [llength $new] < [llength $paths] ? $paths : ""}]
    variable place ""
    ::lookout::chart open [expr {$all ne "" ? $new : $paths}]
}

# The new charts are in view, so now all charts open at the same place.
proc chart::Behind {} {
    variable all
    variable place
    variable from
    variable late
    if {$all eq "" || $from eq "" || [::lookout::chart view] eq $from} return
    after cancel $late
    set place [::lookout::chart view]
    set paths $all
    set all ""
    ::lookout::chart open $paths
}

# The state of the chart changed.
proc chart::State {} {
    variable fitting
    variable place
    lassign [::lookout::chart state] state reason
    switch $state {
        opening { screen::note "Opening the chart…" }
        failed {
            set fitting 0
            screen::note "This chart did not open. $reason" 1
        }
        open {
            screen::note ""
            # An open chart starts as an overview of the world.
            if {$fitting} {
                set fitting 0
                variable all
                variable from ""
                if {$all ne ""} {
                    set from [::lookout::chart view]
                    # The view can be the right one already.
                    variable late [after 2000 { set ::chart::from none; chart::Behind }]
                }
                ::lookout::chart fit
            } elseif {$place ne ""} {
                lassign $place lon lat zoom turn
                set place ""
                ::lookout::chart go $lon $lat -zoom $zoom -rotation $turn
            }
        }
        default { screen::note "" }
    }
}
