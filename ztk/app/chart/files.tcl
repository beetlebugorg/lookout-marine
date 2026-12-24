# Opens a chart from a file. The core draws a prepared chart (.pmtiles). Of
# each other file it makes one first, see library/ready.tcl.
#
#   chart::choose            asks for files, and adds them to the list
#   chart::folder            the same for a folder
#   chart::Dropped PATHS     the same for what a person drops on the window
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
    Add $files
}

proc chart::folder {} { Add [list [tk_chooseDirectory -title "Add a folder with charts" -mustexist 1]] }

# What a person chose goes on the list, so it is there again at the next start.
proc chart::Add {files} {
    destroy .note
    foreach f $files { if {$f ne ""} { ready::prepare $f } }
}

# Files or folders that a person drops on the window go the same way.
proc chart::Dropped {files} {
    screen::note ""
    if {[winfo exists .start]} { start::close }
    if {[page::at] ne "Charts"} { page::open Charts }
    Add $files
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

# The list of the charts changed, and the place stays.
proc chart::Reload {} {
    variable loose
    variable fitting 0
    variable all ""
    variable place [::lookout::chart view]
    ::lookout::chart open [list {*}$loose {*}[::lookout::library charts]]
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
        opening Tell
        failed {
            set fitting 0
            screen::note "This chart did not open. $reason" 1
        }
        open {
            Tell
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
        default Tell
    }
}

# What the app does now, in the line at the top. A pan builds a picture for a
# moment, and only a longer one gets a message.
proc chart::Tell {} {
    after cancel chart::Built
    set text [Step]
    if {$text eq "" && [::lookout::chart building]} {
        if {[winfo exists .note] && [.note.text cget -text] eq "Building chart…"} return
        after 400 chart::Built
    }
    screen::note $text
}
proc chart::Built {} { if {[Step] eq "" && [::lookout::chart building]} { screen::note "Building chart…" } }

proc chart::Step {} {
    lassign [::lookout::chart state] state what
    if {$state eq "opening" && $what eq "symbols"} { return "Preparing the symbols, only at the first start…" }
    if {[ready::finding]} { return "Finding your charts…" }
    if {$state eq "opening"} { return "Opening the chart…" }
}
