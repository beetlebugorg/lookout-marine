# The settings that few people change: the page "Advanced", and the date of the
# chart.

page::define Advanced settings::Advanced
page::define Date settings::Date {string cat "Date of the chart"}
page::section Advanced

proc settings::Advanced {} {
    page::head "Warnings of the chart"
    On "Zoomed in too far" "Lines over a chart that is larger than its survey" overscale
    On "Dangers in shallow water" "Also those that lie in water that is not safe" isolated-dangers
    On "Quality of the survey" "" data-quality
    On "Signs for more information" "" callouts
    On "Edges of the data" "Where a buoyage system or a survey ends" meta-bounds
    page::head Dates
    On "Seasonal objects" "Only when they are there" dates
    On "Mark seasonal objects" "" mark-dates
    page::to "Date of the chart" "" [Day] {page::go Date}
}

# The date of the chart as text
proc settings::Day {} {
    set date [get date]
    if {$date eq ""} { return Today }
    string trim [clock format [clock scan $date -format %Y%m%d -gmt 1] -format "%e %B %Y" -gmt 1]
}

proc settings::Date {} {
    page::say "The chart shows the objects that are there on this day. Use it to look at a trip in another season."
    page::state "The chart shows" "" [Day] [expr {[get date] eq "" ? "good" : "bad"}]
    set at [Scan]
    foreach {unit format} {day %e month %B year %Y} {
        page::step [string totitle $unit] "" [string trim [clock format $at -format $format -gmt 1]] [list settings::Turn $unit]
    }
    page::buttons {{"Back to today" {settings::Set date {}} main}}
}

# The day that the chart shows, in seconds
proc settings::Scan {} {
    set date [get date]
    if {$date eq ""} { set date [clock format [clock seconds] -format %Y%m%d] }
    clock scan $date -format %Y%m%d -gmt 1
}
proc settings::Turn {unit by} { Set date [clock format [clock add [Scan] $by $unit -gmt 1] -format %Y%m%d -gmt 1] }
