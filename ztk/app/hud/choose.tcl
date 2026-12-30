# The choice of the chart: a cell in the bar that says which one a person looks at, and
# the card that opens from it, with a picture of each favorite side by side. One press
# changes the chart, and the place stays.
#
#   choose::cell W         the cell of the bar, with the id `chart`. It is one of the parts
#                          of `hud::upper` (hud/numbers.tcl)
#   choose::show           opens the card, or closes it
#   choose::shown          1 while it is open
#   choose::all            all that a person can look at: dicts with `id`, `name`,
#                          `about`, `group` (own, scan, online), and `on` for the one now
#   choose::take ID        shows it
#   choose::star ID ?BOOL? 1 when it is a favorite, or makes it one
#   choose::page           the rows of the page "All charts"
#
# There are three kinds. `own` is the chart that Lookout draws. A `scan` is a picture on
# this device, such as a scanned paper chart: it shows alone, until a person wants their
# own chart on it. `online` is a map of somebody else. With nothing chosen, the
# favorites are the own chart, all scans, and the online charts that a person added.

namespace eval choose {
    variable cell ""
    # The name of the chart in the middle, and the question for it
    variable here ""
    variable asks ""
    variable turn 0
    variable stars {}
    # What `maps` said the last time
    variable had 0
    # 1 while it is in the line above the numbers
    variable foot 0
}

proc choose::all {} {
    set online [dict get [online::State] active]
    set scan ""
    set out {}
    foreach p [hud::pictures] {
        set on [expr {[dict get $p active] && $online eq ""}]
        if {$on} { set scan [dict get $p name] }
        lappend out [dict create id "scan [dict get $p name]" name [hud::Plain [dict get $p name]] about "On this device" group scan on $on index [dict get $p index]]
    }
    set maps [online::All]
    # One that shows before its link is in the list
    if {$online ne "" && ![dict exists $maps $online]} { dict set maps $online [online::Name $online] }
    dict for {url name} $maps {
        set about [expr {[regexp -nocase {^https?://} $url] ? "Online" : "From a file"}]
        if {[dict exists $::online::known $url]} { regexp {^(Open Waters) (.+)$} $name -> about name }
        lappend out [dict create id "online $url" name $name about $about group online on [expr {$url eq $online}] url $url]
    }
    linsert $out 0 [dict create id own name Normal about "Your charts" group own on [expr {$online eq "" && $scan eq ""}]]
}
proc choose::Now {} { foreach c [all] { if {[dict get $c on]} { return $c } } }

proc choose::take {id} {
    foreach c [all] {
        # A scan below the own chart comes to the top with a press.
        if {[dict get $c id] ne $id || ([dict get $c on] && [dict get $c group] ne "scan")} continue
        if {[dict get $c group] eq "online"} { online::Select [dict get $c url]; break }
        if {[online::shown]} { online::Select "" }
        if {[dict get $c group] eq "scan"} {
            ::lookout::raster select [dict get $c index]
            ::lookout::raster hidechart 1
        } else {
            ::lookout::raster select -1
            ::lookout::raster hidechart 0
        }
    }
    Again
}

# ---- The favorites

proc choose::Stars {} {
    set kept [::lookout::setup favorites]
    if {$kept ne ""} { return $kept }
    set mine [dict get [online::State] links]
    set out own
    foreach c [all] {
        if {[dict get $c group] eq "scan" || ([dict get $c group] eq "online" && [dict exists $mine [dict get $c url]])} { lappend out [dict get $c id] }
    }
    return $out
}
proc choose::star {id {on ""}} {
    set stars [Stars]
    if {$on eq ""} { return [expr {$id in $stars}] }
    set stars [lsearch -all -inline -exact -not $stars $id]
    if {$on} { lappend stars $id }
    # With no star at all the row would be empty, so the own chart stays.
    if {$stars eq ""} { set stars own }
    if {[catch { ::lookout::setup favorites $stars }]} { screen::note "There is no room for more favorites." 1 }
    Again
}

# ---- The cell

proc choose::cell {w} {
    variable cell $w
    frame $w
    ztk::class $w add fix
    label $w.icon -image icon-charts
    label $w.name -text Chart -anchor w
    label $w.value -anchor w
    ztk::class $w.name add name
    ztk::class $w.value add place
    $w configure -takefocus 1
    foreach e {Configure Map} { bind $w <$e> choose::Placed }
    bind $w <Map> {+choose::Moved}
    # "Chart" alone is the name of the chart itself.
    ztk::accessible $w.name -name "Name of the chart"
    foreach p [list $w {*}[winfo children $w]] { bindtags $p [linsert [bindtags $p] 1 HudChart]; $p configure -cursor hand2 }
    # A scan that covers the water in view shows its sign here. While the scan shows, the
    # same place lays the own chart on it, or takes it away.
    button $w.over -width 44 -height 44
    ztk::class $w.over add over
    app::on $w <<LookoutView>> choose::Moved
    app::on $w <<LookoutChart>> choose::Moved
    app::on $w <<LookoutRaster>> choose::Again
    app::on $w <<LookoutOnline>> choose::Again
    app::on $w <<LookoutLibrary>> {facts::Changed 1}
    app::on $w <<LookoutLibrary>> choose::Again
    app::on $w <<LookoutNoaa>> {facts::Changed 0}
    variable had [maps]
    Moved
}
# 1 when the person has a raster map: a picture in the library, or an online chart that they
# added or look at. The list of `lookout::raster` can still have a picture that is gone.
proc choose::maps {} {
    foreach s [::lookout::library list] { if {[dict get $s read] && [dict get $s on] && [dict get $s pictures]} { return 1 } }
    set s [online::State]
    expr {[dict get $s active] ne "" || [dict size [dict get $s links]]}
}
# One of the parts with one place (hud/numbers.tcl). With no choice of a person it comes with
# the first raster map, and the layout says whether it has room.
proc choose::shows {} {
    set marks [hud::marks]
    expr {"nochart" ni $marks && (("chart" in $marks && !$::hud::nochart) || $::hud::charts)}
}
# In the line of a narrow window it has its sign, and in the bar its name above it.
proc choose::form {narrow {pad 0}} {
    variable cell
    variable foot $narrow
    foreach w {icon name value} { grid forget $cell.$w }
    app::class $cell.value [expr {$narrow ? "add" : "remove"}] foot
    if {$narrow} {
        grid $cell.icon -row 0 -column 0 -padx {11 7}
        grid $cell.value -row 0 -column 1 -sticky w -padx {0 8}
    } else {
        grid $cell.name -row 0 -column 1 -sticky w -padx {12 6} -pady [list $pad 0]
        grid $cell.value -row 1 -column 1 -sticky w -padx {12 6}
    }
    grid rowconfigure $cell 0 -weight $narrow
    grid columnconfigure $cell 1 -weight 1
    Role
}
# Blue while its card is open. The button in it is blue for the own chart on the scan, so it
# keeps its color.
proc choose::Lit {on} {
    variable cell
    foreach w [list $cell $cell.icon $cell.name $cell.value] { app::class $w [expr {$on ? "add" : "remove"}] chosen }
}
# Presses the button at X of the screen, and says if there is one.
proc choose::Above {x} {
    variable cell
    set b $cell.over
    if {[winfo manager $b] eq "" || $x < [winfo rootx $b] || $x >= [winfo rootx $b] + [winfo width $b]} { return 0 }
    $b invoke
    return 1
}
proc choose::Pressed {} { if {[change::free]} show }
# A finger that slides away from it and lifts there wants something else.
bind HudChart <ButtonRelease-1> { if {%x >= 0 && %y >= 0 && %x < [winfo width %W] && %y < [winfo height %W]} choose::Pressed }
bind HudChart <Key-space> choose::Pressed
bind HudChart <Key-Return> choose::Pressed

# The core says the name of the chart at a place. It gets a question when the chart
# stands still for a moment, and not for each step of a drag.
proc choose::Moved {} {
    variable asks
    after cancel $asks
    set asks [after 250 choose::Ask]
}
proc choose::Ask {} {
    variable turn
    variable cell
    # Only for a person who sees the answer
    if {(![winfo exists $cell] || ![winfo ismapped $cell]) && ![shown] || [dict get [Now] group] ne "own"} return
    lassign [::lookout::chart view] lon lat
    if {$lon eq ""} return
    ::lookout::pick at $lon $lat -command [list choose::Got [incr turn]]
}
proc choose::Got {n ok answer} {
    variable turn
    variable here
    if {$n != $turn} return
    set name ""
    if {$ok eq "ok"} { foreach thing $answer { if {[dict getdef $thing cell ""] ne ""} { set name [dict get $thing cell]; break } } }
    if {$name eq $here} return
    set here $name
    Again
}

proc choose::Over {} {
    variable cell
    set b $cell.over
    set scan [lindex [hud::pictures] 0]
    set group [dict get [Now] group]
    if {$scan eq "" || $group eq "online" || [change::on]} { place forget $b; return }
    if {$group eq "scan"} {
        set on [expr {![::lookout::raster hidechart]}]
        $b configure -image icon-layers -command choose::Lay
        ztk::class $b [expr {$on ? "add" : "remove"}] chosen
        ztk::accessible $b -name "Your charts on top" -description [expr {$on ? "On" : "Off"}]
    } else {
        $b configure -image icon-charts -command [list choose::take "scan [dict get $scan name]"]
        ztk::class $b remove chosen
        ztk::accessible $b -name "Show [hud::Plain [dict get $scan name]]" -description "It covers the water in view"
    }
    if {[winfo manager $b] eq ""} { place $b -x 0 -rely .5 -anchor w }
    raise $b
}
proc choose::Lay {} { ::lookout::raster hidechart [expr {![::lookout::raster hidechart]}]; Again }

proc choose::Said {} {
    variable here
    set now [Now]
    if {[dict get $now group] ne "own"} { return [dict get $now name] }
    expr {$here eq "" ? "No chart here" : $here}
}

# The cell has another place or width, and the open card stands over it.
proc choose::Placed {} {
    Fit
    if {[shown] || [facts::shown]} { after cancel screen::layout; after idle screen::layout }
}

# The name in the cell: smaller where it has little room, and then with fewer letters. A
# screen reader always gets the whole name.
proc choose::Fit {} {
    variable cell
    set w $cell.value
    set name [hud::Short [Said] 18]
    variable foot
    # In the line of a phone the cell has a sign, and with the button it needs none.
    set over [expr {[winfo manager $cell.over] ne ""}]
    if {$foot} { if {$over} { grid remove $cell.icon } else { grid $cell.icon } }
    grid configure $cell.value -padx [expr {!$foot || $over ? {12 6} : {0 8}}]
    set room [expr {[winfo width $cell] - ($foot && !$over ? 30 + [winfo reqwidth $cell.icon] : 14) - 50 * $over}]
    set small 0
    # Not on the screen yet: it comes again with its size.
    # The sizes of theme.css
    set size [expr {$foot ? 14 : "low" in [ztk::class $w] ? 17 : 20}]
    if {$room > 20 && [font measure [letters $size bold] $name] > $room - 8} {
        set small [expr {!$foot}]
        set font [letters [expr {$foot ? 14 : 15}] bold]
        set whole $name
        while {[string length $name] > 2 && [font measure $font $name] > $room - 8} { set whole [string range $whole 0 end-1]; set name "[string trimright $whole]…" }
        # Two letters say nothing, and in the line the sign is enough.
        if {$foot && [string length $name] < 6 && !$over} { set name "" }
    }
    if {[$w cget -text] ne $name} { $w configure -text $name }
    if {$small != ("small" in [ztk::class $w])} { app::class $w [expr {$small ? "add" : "remove"}] small }
    # The button stands beside the name.
    if {$over} { place $cell.over -width 44 -height [expr {min(44, [winfo height $cell])}] -x [expr {max(0, min([winfo width $cell] - 46, [font measure [letters [expr {$small ? 15 : $size}] bold] $name] + 20))}] }
}

# The whole cell is one button. While a person changes the bar, it has another name.
proc choose::Role {} {
    variable cell
    if {[change::on] || ![winfo exists $cell]} return
    set name "Chart: [Said]"
    if {[dict get [ztk::accessible $cell] -name] ne $name} { ztk::accessible $cell -role button -name $name }
    $cell configure -takefocus 1
}

# Something changed: the cell and the card say it.
proc choose::Again {} {
    variable cell
    # The first map brings the cell, and with the last one it goes.
    variable had
    set has [maps]
    if {$has != $had} { set had $has; screen::layout }
    if {[winfo exists $cell.value]} {
        Over
        Fit
        Role
    }
    if {[shown]} Fill
    if {[page::at] eq "Shown"} page::refresh
}

# ---- The card

proc choose::shown {} { expr {$::goto::kind eq "chart" && [motion::here .goto]} }

proc choose::show {} {
    if {[shown] || [facts::shown]} { goto::close; return }
    screen::Alone .goto
    goto::close
    motion::end .goto
    set ::goto::kind chart
    set w .goto
    frame $w
    foreach class {card docked} { ztk::class $w add $class }
    label $w.title -text "Show the chart as" -justify left
    button $w.all -text All -command choose::Open
    ztk::accessible $w.all -name "All charts"
    button $w.close -image icon-close -width 44 -height 44 -command goto::close
    ztk::accessible $w.close -name "Close the choice of the chart"
    frame $w.row
    foreach {part class} {title title all to row across} { ztk::class $w.$part add $class }
    ztk::class $w.all add chosen
    grid $w.title -row 0 -column 0 -sticky w -padx {20 8} -pady {8 4}
    grid $w.all -row 0 -column 1 -sticky e -pady {8 4}
    grid $w.close -row 0 -column 2 -sticky e -padx {0 1} -pady {8 4}
    grid $w.row -row 3 -column 0 -columnspan 3 -sticky ew
    grid columnconfigure $w 0 -weight 1
    bind $w <Destroy> {if {"%W" eq ".goto"} online::Rest}
    facts::Forget
    Fill
    if {$::choose::here eq ""} Ask
    screen::layout
    focus $w.close
}
# With very large text on a small screen the tiles keep their words and lose their pictures.
# Where that is not enough (2), the line of the chart has only its number: the rest is behind it.
proc choose::Low {step} {
    foreach t [winfo children .goto.row] { $t configure -compound [expr {$step ? "none" : "top"}] }
    if {[winfo exists .goto.chart]} { .goto.chart configure -text [facts::Words [expr {$step < 2}]] }
}
proc choose::Open {} { goto::close; page::open Shown }

proc choose::Fill {} {
    variable stars
    set w .goto
    set all [lmap c [all] { if {![star [dict get $c id]] && ![dict get $c on]} continue; set c }]
    set ids [lmap c $all { dict get $c id }]
    if {$ids ne $stars || ![winfo exists $w.row.t0]} { destroy {*}[winfo children $w.row]; set stars $ids }
    set n -1
    foreach c $all {
        set t $w.row.t[incr n]
        set image [Picture $c tile .goto]
        if {![winfo exists $t]} {
            button $t -compound top -command [list choose::take [dict get $c id]]
            ztk::class $t add look
            flex $t
        }
        if {$image in {"" icon-charts}} { set image icon-tilecharts }
        $t configure -image $image -text "[hud::Short [dict get $c name] 14]\n[dict get $c about]"
        ztk::class $t [expr {[dict get $c on] ? "add" : "remove"}] chosen
        ztk::accessible $t -name [dict get $c name] -description [expr {[dict get $c on] ? "Chosen" : [dict get $c about]}]
    }
    # The last tile leads to a new one.
    if {![winfo exists $w.row.add]} {
        button $w.row.add -image icon-tileplus -text "Add a\nchart" -compound top -command {goto::close; page::open "Add online"}
        ztk::class $w.row.add add look
        ztk::accessible $w.row.add -name "Add a chart"
        flex $w.row.add
    }
    # The own chart leads to the facts of the one in the middle.
    facts::about [expr {[dict get [Now] group] eq "own" ? $::choose::here : ""}]
    # A person who looks at a scan can lay their own chart on it. The switch stands above the
    # pictures too.
    set scan [expr {[dict get [Now] group] eq "scan"}]
    if {!$scan} { destroy $w.top $w.says } elseif {![winfo exists $w.top]} {
        label $w.says -text "Your charts on top" -anchor w
        checkbutton $w.top -variable ::choose::ontop -command {::lookout::raster hidechart [expr {!$::choose::ontop}]}
        ztk::class $w.says add row
        ztk::class $w.top add switch
        ztk::accessible $w.top -name "Your charts on top"
        grid $w.says -row 2 -column 0 -sticky w -padx {20 8} -pady {0 8}
        grid $w.top -row 2 -column 1 -columnspan 2 -sticky e -padx {0 14} -pady {0 8}
        lower $w.says $w.row
        lower $w.top $w.row
    }
    variable ontop [expr {![::lookout::raster hidechart]}]
}

# The core draws the own chart only as it shows now, so beside a scan it keeps the picture
# that it had, as long as the card or the page is open. A scan has its sign: a picture
# taken in the moment of the change could be that of the other chart.
proc choose::Picture {c kind on} {
    if {[dict get $c group] eq "online"} { return [online::Picture [dict get $c url] $kind $on] }
    if {[dict get $c group] eq "scan"} { return "" }
    if {[dict get $c on]} { return [online::Picture "" $kind $on] }
    set key [list "" $kind]
    if {![dict exists $::online::pictures $key]} { return "" }
    lassign [dict get $::online::pictures $key] image state
    # One that is still in the making would be of the scan.
    if {$state ne "ready"} { dict unset ::online::pictures $key; return "" }
    return $image
}

# ---- The page "All charts"

proc choose::page {} {
    set group ""
    foreach c [all] {
        if {[dict get $c group] ne $group} {
            set group [dict get $c group]
            page::head [dict get {own "Drawn by Lookout" scan "Pictures on this device" online "Online, from others"} $group]
        }
        set url [expr {$group eq "online" ? [dict get $c url] : ""}]
        set id [dict get $c id]
        set about [dict get {own "Your charts" scan "With no color for your safe depth" online ""} $group]
        set image [Picture $c list .page]
        page::choice [dict get $c name] [expr {$group ne "online" ? $about : [dict exists $::online::known $url] ? "[dict get $c about], online" : [online::About $url]}] [dict get $c on] [list choose::take $id] \
            [expr {$image eq "" ? "icon-charts" : $image}] [expr {$group eq "online" ? [list page::go Online $url] : ""}] \
            [list [star $id] [list choose::star $id]]
    }
    page::say "The star puts a chart into the row above the bar."
}
