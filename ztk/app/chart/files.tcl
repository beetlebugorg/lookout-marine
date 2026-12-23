# Opens a chart from a file. The core opens a prepared chart (.pmtiles). It
# cannot open a cell (.000) before `lookout::library prepare` exists.
#
#   chart::choose            asks for the files
#   chart::open PATHS        opens them and shows all of the chart

namespace eval chart { variable fitting 0 }

proc chart::choose {} {
    set files [tk_getOpenFile -title "Open a chart" -multiple 1 -filetypes {{"Charts" .pmtiles} {"All files" *}}]
    if {$files ne ""} { open $files }
}

proc chart::open {files} {
    variable fitting 1
    ::lookout::chart open $files
}

# The state of the chart changed.
proc chart::State {} {
    variable fitting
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
            if {$fitting} { set fitting 0; ::lookout::chart fit }
        }
        default { screen::note "" }
    }
}
