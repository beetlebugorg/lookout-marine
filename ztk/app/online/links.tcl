# The charts by link: the page "Shown now" with a picture of each chart, the page
# of one online chart, and the page to add one. One chart shows at a time: the chart of
# Lookout, or one of these. The core keeps the list (`lookout::online`).
#
#   online::start       gives the core the network, one time at the start
#   online::Row         the row of the page "Charts" that goes to "Shown now"
#   online::open        the page "Shown now"
#   online::Note        one line for a settings page that does nothing now
#   online::credit W    the label with the credit of the map service
#   online::shown       1 while an online chart shows

namespace eval online {
    # Charts that each person can choose at once
    variable known {
        https://tiles.openwaters.io/seamap/style.json "Open Waters Seamap"
        https://tiles.openwaters.io/seascape/style.json "Open Waters Seascape"
    }
    # What a person chose, until the core has read it
    variable wanted ""
    variable begun 0
    # The count of links in the first state that knows the chosen one
    variable turn 0
    variable link ""
    # The pictures: {URL KIND} to {PLACE IMAGE STATE}
    variable pictures {}
    # The key of a picture to the other kind that it needs
    variable kinds {}
    # The place that the pictures show
    variable place {}
    variable label ""
}

page::define Shown online::Gallery {string cat "Shown now"}
page::define Online online::One online::Name
page::define "Add online" online::Add {string cat "Add an online chart"}

proc online::start {} {
    ::lookout::online loader online::Load
    app::on . <<LookoutOnline>> online::Changed
}

# The core asks for a file, or needs it no more. A file of this device is read
# only when the core says that the person named it.
proc online::Load {ok words} {
    if {$ok ne "ok"} return
    lassign $words what id url file
    switch $what {
        cancel { net::drop $id }
        clear { net::drop }
        get {
            if {[regexp -nocase {^https?://} $url]} { net::small $id $url [list ::lookout::online give $id]; return }
            set bytes ""
            if {$file} { catch { set f [::open [Path $url] rb]; set bytes [read $f] } }
            if {[info exists f]} { close $f }
            ::lookout::online give $id $bytes [expr {$bytes eq "" ? 0 : 200}]
        }
    }
}
proc online::Path {url} {
    if {![string match -nocase file://* $url]} { return $url }
    set path [regsub -nocase {^file://(localhost)?} $url ""]
    # %20 and the like, as UTF-8
    set path [encoding convertfrom -profile replace utf-8 [subst -novariables -nocommands [regsub -all {%([0-9a-fA-F]{2})} [string map {\\ \\\\} [encoding convertto utf-8 $path]] {\\x\1}]]]
    regsub {^/([A-Za-z]:)} $path {\1}
}

proc online::State {} {
    set s [::lookout::online state]
    expr {$s eq "" ? {active "" credit "" problem "" busy 0 missing 0 added 0 links {}} : $s}
}
proc online::shown {} { expr {[dict get [State] active] ne ""} }

proc online::Changed {} {
    variable wanted
    variable label
    set s [State]
    variable begun
    if {$label ne ""} {
        set credit ""
        if {[dict get $s active] ne ""} {
            set credit [dict get $s credit]
            # An empty place must not look like open water.
            if {[dict get $s missing]} { set credit [string trim "Parts of this chart are missing: no answer from its service.\n$credit"] }
        } elseif {[dict get $s missing]} { set credit "Parts of this chart are missing. Lookout tries again." }
        if {[$label cget -text] ne $credit} { $label configure -text $credit; screen::layout }
    }
    variable turn
    # A state from before the link can still have the problem of the last one.
    if {[dict get $s added] < $turn} {} elseif {[dict get $s busy]} { set begun 1 } elseif {$begun || [dict get $s active] eq $wanted || [dict get $s problem] ne ""} {
        set begun 0
        # A wrong link on the page to add one: the page says why, and stays.
        if {[page::at] eq "Add online" && $wanted ne "" && [dict get $s problem] eq ""} { set wanted ""; page::back; return }
        set wanted ""
    }
    Again
    if {[page::at] in {Charts Shown Online "Add online" Display Depths Text}} page::refresh
}

# ---- The credit

# The terms of the map services ask for it, so it has a place on each screen.
proc online::credit {w} {
    variable label $w
    label $w -justify left
    ztk::class $w add credit
}

# ---- The pictures

# The image of a chart at the place of now. KIND is `list` or `large`.
proc online::Picture {url kind} {
    variable pictures
    variable place
    if {$pictures eq ""} { bind .page <Destroy> {if {"%W" eq ".page"} online::Rest} }
    if {$place eq ""} { set place [lrange [::lookout::chart view] 0 1] }
    set key [list $url $kind]
    if {![dict exists $pictures $key]} {
        dict set pictures $key [list "" ask]
        Ask $key
    }
    lassign [dict get $pictures $key] image state
    expr {$image eq "" && $kind eq "list" && $state eq "none" ? "icon-charts" : $image}
}

proc online::Ask {key} {
    variable place
    variable pictures
    dict set pictures $key [lreplace [dict get $pictures $key] 1 1 busy]
    variable kinds
    lassign $key url kind
    if {[dict exists $kinds $key]} { set kind [dict get $kinds $key] }
    # Two pixels for each point, for a screen with small pixels
    set size [dict get {list {9 144 108 0} drawn {9 144 108 1} large {12 880 360 1}} $kind]
    lassign $size zoom w h render
    ::lookout::online picture $url {*}$place $zoom $w $h -render $render -command [list online::Got $key]
}

proc online::Got {key ok answer} {
    variable pictures
    if {![dict exists $pictures $key]} return
    lassign $answer state data
    if {$ok ne "ok"} { set state none }
    set image [lindex [dict get $pictures $key] 0]
    if {$state eq "ready"} {
        if {$image eq ""} { set image [image create photo -density 2] }
        $image configure -data $data -format ppm
        dict set pictures $key [list $image ready]
        # The rows can be in the making.
        after idle page::refresh
        return
    }
    # A chart with no tile that is a picture: the core draws one.
    if {$state eq "none" && [lindex $key 1] eq "list" && [lindex $key 0] ne ""} { Swap $key drawn; return }
    dict set pictures $key [list $image $state]
    if {$state eq "none"} { after idle page::refresh }
}

# The picture of KEY gets another KIND from the core, and keeps its place.
proc online::Swap {key kind} {
    variable pictures
    variable kinds
    if {[dict exists $kinds $key]} { dict set pictures $key [list "" none]; after idle page::refresh; return }
    dict set kinds $key $kind
    dict set pictures $key [list "" ask]
    Ask $key
}

# A picture that was not ready can be ready now.
proc online::Again {} {
    variable pictures
    dict for {key p} $pictures { if {[lindex $p 1] eq "pending"} { Ask $key } }
}

# The page is gone: the core stops the work, and the next page has new pictures.
proc online::Rest {} {
    variable pictures
    variable place {}
    if {$pictures eq ""} return
    ::lookout::online rest
    dict for {- p} $pictures { if {[lindex $p 0] ne ""} { image delete [lindex $p 0] } }
    set pictures {}
    variable kinds {}
}

# ---- The page "Shown now"

# URL to the name: the known ones first
proc online::All {} {
    variable known
    dict merge $known [dict map {url name} [dict get [State] links] { if {[dict exists $known $url]} { dict get $known $url } elseif {$name ne ""} { set name } else { Host $url } }]
}
proc online::Host {url} { if {[regexp {^https?://([^/:]+)} $url - host]} { return $host }; file tail $url }

proc online::About {url} {
    variable known
    variable wanted
    if {$wanted eq $url && $url ne ""} { return "Reading it…" }
    if {$url eq ""} { return "Drawn from your charts" }
    if {![regexp -nocase {^https?://} $url]} { return "From a file of this device" }
    expr {[dict exists $known $url] ? "Online chart" : "Online, from [Host $url]"}
}

proc online::open {} {
    if {[page::at] eq ""} { page::open Charts }
    page::go Shown
}

proc online::Row {} {
    set url [dict get [State] active]
    page::to "Shown now: [expr {$url eq "" ? "Lookout chart" : [Name $url]}]" [About $url] "" online::open
}

proc online::Gallery {} {
    set s [State]
    foreach {url name} [list "" "Lookout chart" {*}[All]] {
        page::choice $name [About $url] [expr {$url eq [dict get $s active]}] [list online::Select $url] [Picture $url list] \
            [expr {$url eq "" ? "" : [list page::go Online $url]}]
    }
    Problem $s
    page::to "Add an online chart" "With its link, or from a file" "" [list page::go "Add online"]
}
proc online::Problem {s} {
    if {[dict get $s problem] ne ""} { page::state "It did not open" "[string trimright [string toupper [dict get $s problem] 0 0] .]." "" bad }
}

proc online::Want {url} {
    variable wanted $url
    variable turn [expr {[dict get [State] added] + 1}]
    ::lookout::online add $url
}

proc online::Select {url} {
    if {$url ne "" && ![dict exists [dict get [State] links] $url]} { Want $url } else { ::lookout::online select {*}[expr {$url eq "" ? "" : [list $url]}] }
    page::refresh
}

# For the settings that shape only the chart of Lookout
proc online::Note {} {
    if {[shown]} { page::say "An online chart shows now. It looks as its maker drew it, so this page does not change it." }
}

# ---- One online chart

proc online::Name {url} { expr {[dict exists [All] $url] ? [dict get [All] $url] : "Online chart"} }

proc online::One {url} {
    variable known
    set s [State]
    set active [expr {[dict get $s active] eq $url}]
    set image [Picture $url large]
    lassign [page::own [list picture $url]] w new
    if {$new} {
        frame $w.room -height 180
        ztk::class $w.room add clear
        label $w.picture -anchor center
        ztk::class $w.picture add thumb
        ztk::accessible $w.picture -role image -name "Picture of the chart"
        place $w.picture -in $w.room -x 0 -y 0 -relwidth 1 -relheight 1
        bind $w.room <Configure> [list apply {{l width} { $l configure -wraplength [expr {max(40, $width - 16)}] }} $w.picture %w]
        grid $w.room -sticky ew -padx 20 -pady {8 6}
        grid columnconfigure $w 0 -weight 1
    }
    if {[$w.picture cget -image] ne $image} { $w.picture configure -image $image }
    set none [expr {$image eq "" ? [lindex [dict get $::online::pictures [list $url large]] 1] : ""}]
    page::Set $w.picture [dict get {"" "" ask "" busy "" pending "Drawing a picture of this place…" none "There is no picture of this place."} $none]
    if {$active} { page::state "Shown now" "" "" good } else { page::buttons [list [list "Show this chart" [list online::Select $url] main]] }
    Problem $s
    page::say "Not for navigation. The chart looks as its maker drew it. Depths and marks can be missing, old, or wrong, and Lookout does not change them."
    page::state "Where it comes from" $url "" none
    if {$active && [dict get $s credit] ne ""} { page::state "Made by" [dict get $s credit] "" none }
    if {![dict exists [dict get $s links] $url]} return
    set more [list [list [expr {[dict get $s busy] ? "Reading it…" : "Read it again"}] [list ::lookout::online refresh $url]]]
    if {![dict exists $known $url]} { lappend more [list Remove [list online::Remove $url]] }
    page::buttons $more
}

proc online::Remove {url} {
    ::lookout::online remove $url
    page::back
}

# ---- A new one

proc online::Add {} {
    variable link
    variable wanted
    set s [State]
    page::say "A map service gives you the link: a MapLibre style, or a TileJSON."
    page::field Link [expr {$wanted ne "" ? "Reading it…" : "It begins with https:// and often ends with .json"}] $link {set ::online::link} online::Go 0 url
    if {$wanted eq ""} { Problem $s }
    page::buttons {{"Add it" online::Go main} {"From a file" online::File}}
    page::say "Not for navigation. Lookout shows the chart as its maker drew it."
}

proc online::Go {} {
    variable link
    set url [string trim $link]
    if {$url eq ""} return
    Want $url
    page::refresh
}

proc online::File {} {
    variable link
    set file [tk_getOpenFile -title "Add an online chart" -filetypes {{"Map styles" .json} {"All files" *}}]
    if {$file eq ""} return
    set link $file
    Go
}
