# The report: what the chart has at a place, in words.
#
#   pick::ask X Y ?symbol?   asks for the place at X Y of the chart, and shows
#                            it. With `symbol` it shows only a vessel or another
#                            symbol of a plugin, and closes when there is none.
#   pick::object ID ?X Y?    shows the symbol ID of a plugin, or the one at X Y
#   pick::these LIST LON LAT X Y   shows these objects of the core
#   pick::close
#   pick::shown          1 while the report is there
#
# A vessel or another symbol of a plugin comes before the objects of the chart.
# "Chart data" opens a fold with each attribute as the chart file has it. The
# up and down arrows go through the objects.
# Its card stays with it: it has the newest values, and goes with the vessel.
# What opens comes out of the thing that a person touched. The report of the line
# at the top grows out of that line, and the line is its first line (`top`). It has
# at most the upper half, and a pull at it brings the rest. A push up, its arrow, a
# press on its first line or on the chart, and Escape send it back into the line. On
# a narrow window each report is there. On a wide one the report of a vessel that a
# person clicked is a card beside it, and moves with it (app/screen.tcl places both).

namespace eval pick {
    # See pick::inset
    variable insets {0 0}
    variable card .report
    variable things {}
    variable index 0
    # The place that a person asked for. An answer for an older one is late.
    variable turn 0
    # 1 while the fold with the data of the chart is open
    variable fold 0
    # 1 while the line at the top opens it, and 1 when the line opened this one
    variable by_line 0
    variable line 0
    # 1 while the report of the line goes back into it
    variable homing 0
    # 1 for the form that grows out of the line, 1 when it has more than the upper
    # half, its two heights, and the width of the card
    variable top 0
    variable tall 0
    variable heights {0 0}
    variable wide 370
    # Where it is on the screen, until the report has its place
    variable touched ""
    # The symbol of a plugin that the card shows, what it said, when the card
    # asks again, and how often it got no answer
    variable symbol ""
    variable said ""
    variable next ""
    variable missed 0
    # 1 when the report can lack a thing, as the charts of its place still opened
    variable early 0
    # The words of a sailor for the short ones of a plugin
    variable words {
        SOG {Speed "%s"} COG {Course "%s"} HDG {Heading "%s"} Age {"Last report" "%s ago"}
        CPA {"Passes at" "%s"} TCPA {"Passes in" "%s"}
    }
}

proc pick::shown {} { variable card; motion::here $card }

proc pick::ask {x y {only ""}} {
    variable turn
    variable touched
    variable by_line
    variable line $by_line
    variable early [chart::Waits]
    incr turn
    set touched [list $x $y]
    ::lookout::pick symbol $x $y -command [list pick::Symbol $turn $x $y $only]
}

# Shows these objects of the place, which somebody asked for before.
proc pick::these {list lon lat x y} {
    variable turn
    variable touched [list $x $y]
    variable by_line
    variable line $by_line
    # The answer is a moment old, and a chart can have come meanwhile.
    variable early [expr {$::chart::rounds ne ""}]
    incr turn
    Show $list $lon $lat
}

proc pick::object {id {x ""} {y ""}} {
    variable turn
    variable touched
    variable by_line
    variable line $by_line
    incr turn
    set touched [expr {$x eq "" ? "" : [list $x $y]}]
    ::lookout::pick symbol -id $id -command [list pick::Symbol $turn $x $y object]
}

proc pick::Symbol {mine x y only status value args} {
    variable turn
    if {$mine != $turn} return
    if {$status eq "ok" && $value ne ""} {
        Live $value
        guest::Tapped [dict get $value id]
        return
    }
    # A plugin can have other names for its symbols than for its rows.
    if {$only eq "object" && $x ne ""} {
        variable line
        variable by_line $line
        ask $x $y symbol
        set by_line 0
        return
    }
    if {$only ne ""} { close; return }
    ::lookout::chart place $x $y -command [list pick::Place $mine]
}

# ---- A symbol that moves

proc pick::Live {value} {
    variable symbol
    variable said
    variable missed 0
    variable early 0
    set said $value
    Show [list [Thing $value]] [dict get $value lon] [dict get $value lat]
    set symbol [dict get $value id]
    Later
}

# The same form as an object of the chart. How near a vessel comes stands first,
# and a line that only repeats the title goes.
# The words of the standard are British, and the app writes American: only in a name
# of a row and in a value of a list of the standard, never in a text that the maker
# of the chart wrote, as the name of a place.
namespace eval pick {
    variable american {Colour Color colour color Discoloured Discolored discoloured discolored Harbour Harbor harbour harbor Centreline Centerline centreline centerline}
    variable listed {{yacht harbour/marina} {yacht harbor/marina} {fishing harbour} {fishing harbor} {service harbour} {service harbor} {historical artefacts} {historical artifacts}}
}

# The year of a notice has two digits: 50 to 99 are of the last century. The charts
# of NOAA have notices from 1971 on.
proc pick::Year {two} { expr {$two >= "50" ? "19$two" : "20$two"} }

# The source of an object as the chart has it, in words for a sailor. It has four
# parts: country, office, kind, and name. "12/25" in a notice is issue 12 of 2025,
# and no date. A text of another form stays as it is: a chart of another country has
# codes of its own.
proc pick::Origin {text} {
    # The charts write the kind and the words with large and small letters, and with
    # spaces and commas where they like.
    if {![regexp -nocase {^[A-Z]{2},[A-Z0-9]{2},(graph|reprt),\s*(.+)$} $text -> kind name]} { return $text }
    set kind [string tolower $kind]
    if {$kind eq "graph" && [regexp -nocase {^Chart (\S+)$} $name -> number]} { return "Paper chart $number" }
    if {$kind eq "reprt"} {
        if {[regexp -nocase {^(\d+)(?:st|nd|rd|th)?\s*CGD,?\s*LNM\s*(\d+)/(\d\d)$} $name -> district issue year]} {
            return "Coast Guard District $district, Local Notice to Mariners [scan $issue %d] of [Year $year]"
        }
        if {[regexp -nocase {^LNM\s*(\d+)/(\d\d)$} $name -> issue year]} { return "Local Notice to Mariners [scan $issue %d] of [Year $year]" }
        if {[regexp {^USCG Light List,?\s+(.+)$} $name -> volume]} { return "Coast Guard Light List, $volume" }
    }
    return "[expr {$kind eq "graph" ? "Drawing" : "Report"}] $name"
}

# The line below a report: the chart, the source, its date, and the scales. A short
# fact stays in one piece, so the line breaks at a dot and leaves no word alone.
proc pick::Foot {text} {
    set facts {}
    foreach fact [split [regsub -all {\s+\u00b7\s+} $text \u0001] \u0001] {
        set fact [Origin $fact]
        if {[string length $fact] <= 24} { set fact [string map [list " " \u00a0] $fact] }
        lappend facts $fact
    }
    join $facts "\u00a0\u00b7 "
}

# The object THING of the chart with the words that a person reads
proc pick::Plain {thing} {
    variable american
    variable listed
    if {[dict exists $thing rows]} {
        dict set thing rows [lmap r [dict get $thing rows] {
            if {[dict exists $r label]} { dict set r label [string map $american [dict get $r label]] }
            if {[dict exists $r value]} {
                set parts [lmap v [split [dict get $r value] ,] { string trim $v }]
                set known 0
                foreach v $parts { incr known [dict exists $listed $v] }
                if {$known} { dict set r value [join [lmap v $parts { expr {[dict exists $listed $v] ? [dict get $listed $v] : $v} }] ", "] }
            }
            set r
        }]
    }
    if {[dict exists $thing footnote]} { dict set thing footnote [Foot [dict get $thing footnote]] }
    return $thing
}

proc pick::Thing {value} {
    variable words
    set first {}
    set rest {}
    foreach row [dict get $value rows] {
        if {[lindex $row 0] in {CPA TCPA}} { lappend first $row } elseif {[join $row] ne [dict get $value title]} { lappend rest $row }
    }
    set rows [lmap row [concat $first $rest] {
        lassign $row name text
        # The plugin has its own units here, and the list of the ships has those of
        # the app.
        if {$name eq "CPA" && [scan $text {%f %[m]%s} meters unit rest] == 2} { set text [table::text distance $meters] }
        if {$name eq "TCPA" && [scan $text {%f %[min]%s} minutes unit rest] == 2} { set text [table::text duration [expr {$minutes * 60}]] }
        lassign [dict getdef $words $name [list $name %s]] title form
        # With no distance it is why there is none.
        if {$name eq "CPA" && ![string match {[0-9]*} $text]} { set title Pass }
        set name $title
        list label $name value [string map [list %s $text] $form] depth 0 file ""
    }]
    dict create title [table::Called [dict get $value title]] rows $rows
}

# Writes only the lines with a new value, so a person who reads further down
# stays there. It gives 0 when the card has other lines now.
proc pick::Renew {old new} {
    variable column
    variable card
    set lines {}
    set n 0
    foreach a [dict get $old rows] b [dict get $new rows] {
        if {$a eq "" || $b eq "" || [dict get $a label] ne [dict get $b label]} { return 0 }
        lassign [list [dict get $a value] [dict get $b value]] was is
        if {[string first \n "[dict get $a label]$was$is"] >= 0} { return 0 }
        set beside [Beside $column $is]
        if {$beside != [Beside $column $was]} { return 0 }
        incr n [expr {$beside ? 1 : 2}]
        if {$was ne $is} { lappend lines $n.[expr {$beside ? [string length [dict get $a label]] + 1 : 0}] $n.end $is }
    }
    variable needs {}
    Title $new
    $card.rows configure -state normal
    foreach {from to text} $lines { $card.rows replace $from $to $text value }
    $card.rows configure -state disabled
    return 1
}

proc pick::Later {} {
    variable next
    after cancel $next
    set next [after 1000 pick::Again]
}

proc pick::Again {} {
    variable turn
    variable symbol
    ::lookout::pick symbol -id $symbol -command [list pick::News $turn]
}

proc pick::News {mine status value args} {
    variable turn
    variable said
    variable missed
    variable things
    variable place
    if {$mine != $turn} return
    if {$status ne "ok" || $value eq ""} {
        # A new chart starts the plugins again, and that takes a moment.
        if {[incr missed] < 3} { Later; return }
        set title [dict get $said title]
        close
        screen::note "[expr {$title eq "" ? "This symbol" : $title}] is no longer on the chart."
        return
    }
    set missed 0
    Later
    if {$value eq $said} return
    set said $value
    set old [lindex $things 0]
    set new [Thing $value]
    set things [list $new]
    if {![Renew $old $new]} Fill
    set place [list [dict get $value lon] [dict get $value lat]]
    ::lookout::chart pin report {*}$place
    screen::layout
}

proc pick::Place {mine status value args} {
    variable turn
    if {$mine != $turn || $status ne "ok"} return
    ::lookout::pick at {*}$value -command [list pick::Objects $mine $value]
}

proc pick::Objects {mine at status value args} {
    variable turn
    if {$mine != $turn} return
    if {$status ne "ok"} { set value [list [dict create title "The report did not open" subtitle $value]] }
    if {$value eq ""} { set value [list [dict create title "Nothing here" subtitle "The chart has no information here."]] }
    Show $value {*}$at
}

proc pick::Show {list lon lat} {
    variable card
    variable things [lmap thing $list { Plain $thing }]
    variable index 0
    variable place [list $lon $lat]
    variable fold 0
    variable symbol ""
    variable next
    after cancel $next
    if {![shown]} Make
    # The page would cover the card.
    if {[page::shown] && [screen::beside] eq ""} page::close
    ::lookout::chart pin report $lon $lat
    Fill
    screen::layout
    Whole
}

# The charts of the place are there now, so the report asks once more. What a person
# reads stays where it is, as long as the chart still has it.
proc pick::Whole {} {
    variable early
    variable turn
    variable place
    variable symbol
    if {!$early || ![shown] || $symbol ne "" || [chart::Waits]} return
    set early 0
    ::lookout::pick at {*}$place -command [list pick::More $turn]
}

proc pick::More {mine status value args} {
    variable turn
    variable things
    variable index
    variable fold
    variable card
    if {$mine != $turn || $status ne "ok" || $value eq ""} return
    set new [lmap thing $value { Plain $thing }]
    if {$new eq $things} return
    set now [lindex $things $index]
    set things $new
    # At the first thing a person sees what is the most important now.
    set at [expr {$index ? max(0, [lsearch -exact $new $now]) : 0}]
    set index $at
    if {[lindex $new $at] eq $now} { Count } else { set fold 0; Fill }
    screen::layout
}

proc pick::Make {} {
    variable card
    variable form 0
    variable top 0
    variable tall 0
    variable needs {}
    motion::end $card
    frame $card
    ztk::class $card add card
    label $card.title -anchor w -justify left
    ztk::class $card.title add title
    label $card.sub -anchor w -justify left
    ztk::class $card.sub add sub
    button $card.close -image icon-close -width 44 -height 44 -command pick::close
    ztk::accessible $card.close -name "Close the report"
    # A ring around the object. The fingers go through it.
    frame .mark
    # Two frames, and not the outline of one: an outline lies on the panels too.
    ztk::class .mark add mark
    frame .mark.ring
    ztk::class .mark.ring add ring
    place .mark.ring -relwidth 1 -relheight 1
    chart::over .mark
    chart::over .mark.ring
    text $card.rows -wrap word -state disabled -highlightthickness 0 -borderwidth 0 -padx 0 -pady 0 -cursor "" -yscrollcommand [list pick::Scrolled $card.bar] -width 10 -height 4
    ztk::class $card.rows add report
    ztk::accessible $card.rows -name "Chart report"
    scrollbar $card.bar -command [list $card.rows yview]
    # More lines below fade out, so none is cut through its middle.
    frame $card.rows.fade -height 28
    ztk::class $card.rows.fade add fade
    button $card.next -image icon-list -compound left -command pick::Next
    button $card.copy -image icon-copy -compound left -text Copy -command pick::Copy
    foreach b {next copy} { ztk::class $card.$b add press }
    grid $card.title -row 0 -column 0 -sticky w -padx [list $::screen::inside 0] -pady {8 0}
    grid $card.close -row 0 -column 1 -columnspan 2 -sticky ne -padx {4 1} -pady {8 0}
    grid $card.sub -row 1 -column 0 -columnspan 3 -sticky w -padx $::screen::inside -pady {0 8}
    grid $card.rows -row 2 -column 0 -columnspan 2 -sticky nsew -padx [list $::screen::inside 8]
    grid columnconfigure $card 0 -weight 1
    grid rowconfigure $card 2 -weight 1
    frame $card.buttons
    ztk::class $card.buttons add clear
    grid $card.buttons -row 3 -column 0 -columnspan 3 -sticky ew -padx $::screen::inside -pady {16 19}
    grid columnconfigure $card.buttons {0 1} -weight 1
    grid propagate $card 0
    # The edge that a finger pulls for more
    frame $card.grab
    ztk::class $card.grab add grab
    motion::pull [list $card.title $card $card.sub $card.buttons $card.grab] $card pick::close pick::stretch
}

# The bar is there only when the rows do not fit.
proc pick::Scroll {} { variable card; if {[winfo exists $card.rows]} { Scrolled $card.bar {*}[$card.rows yview] } }

proc pick::Scrolled {bar first last} {
    # The text tells it one more time when the report goes.
    if {![winfo exists $bar]} return
    variable top
    # While the card grows, a bar would come and go.
    if {$top && [motion::grows [winfo parent $bar]]} { place forget $bar; return }
    $bar set $first $last
    set card [winfo parent $bar]
    if {$last >= 1} { place forget $card.rows.fade } elseif {[winfo manager $card.rows.fade] eq ""} { place $card.rows.fade -in $card.rows -x 0 -rely 1 -anchor sw -relwidth 1 }
    if {$top} {
        # It lies in the margin, so no line of the text gets another end.
        grid forget $bar
        if {$first <= 0 && $last >= 1} { place forget $bar } else { place $bar -in $card.rows -relx 1 -x 4 -y 0 -relheight 1 -anchor nw }
        return
    }
    place forget $bar
    if {$first <= 0 && $last >= 1} { grid forget $bar } elseif {[winfo manager $bar] eq ""} {
        grid $bar -row 2 -column 2 -sticky ns -padx {0 8}
    }
}

proc pick::Fill {} {
    variable needs {}
    variable card
    variable things
    variable index
    variable fold
    set thing [lindex $things $index]
    set known [dict merge {title "" subtitle "" rows {} notes {} empty "" footnote "" source {}} $thing]
    # The title says the name already.
    dict set known rows [lmap r [dict get $known rows] { if {[dict get $r label] eq "Name" && [dict get $r value] eq [dict get $known title]} continue; set r }]
    Title $known
    variable form
    variable wide
    $card.sub configure -text [dict get $known subtitle] -wraplength [expr {($form ? 520 : $wide) - 2 * $::screen::inside - 2}]
    if {[dict get $known subtitle] eq ""} { grid remove $card.sub } else { grid $card.sub }
    set t $card.rows
    $t configure -state normal
    $t delete 1.0 end
    variable column [Column [dict get $known rows]]
    foreach {part text} [Text $known] {
        if {[$t index end-1c] ne "1.0"} { $t insert end [expr {$part eq "value" && [Beside $column $text] ? "\t" : "\n"}] value }
        $t insert end $text $part
    }
    if {[dict get $known source] ne ""} { Source $t [dict get $known source] }
    $t configure -state disabled
    $t tag configure label -font [letters 14] -spacing1 8
    $t tag configure value -font [letters 16 bold]
    $t configure -tabs [expr {$column ? $column : ""}]
    $t tag configure note -font [letters 16] -spacing1 8
    $t tag configure raw -font [letters 14]
    # An open fold begins at the top, so a person sees its data at once.
    $t yview [expr {$fold ? "data" : "1.0"}]
    Count
}

# What a press shows, so a person knows when all of them were there
proc pick::Count {} {
    variable card
    variable things
    variable index
    $card.next configure -text "Next: [expr {($index + 1) % [llength $things] + 1}] of [llength $things]"
    Buttons
}

# The place of the values, or 0 when they stand below their labels
proc pick::Column {rows} {
    set all 0
    foreach r $rows { set all [expr {max($all, [font measure [letters 14] [dict get $r label]] + 14)}] }
    expr {$all <= 165 ? $all : 0}
}

# 1 when a value has room beside its label. A longer one stands below it, in the
# full width.
proc pick::Beside {column value} {
    variable form
    variable top
    variable wide
    # The gaps at the sides and the scrollbar take 64, and 34 without its own column.
    set room [expr {($form ? 520 - 168 : $wide) - ($top ? 45 : 64) - $column}]
    expr {$column && [string first \n $value] < 0 && [font measure [letters 16 bold] $value] <= $room}
}

# The height that all of the report needs in the width W
proc pick::need {w} {
    variable card
    variable form
    variable needs
    # The chart asks at each step of a drag, and the answer changes only with
    # the content, the form, and the width.
    if {[dict exists $needs $form,$w]} { return [dict get $needs $form,$w] }
    # It has its width before its height. A new card waits outside the window, as
    # `update idletasks` shows a picture, and one that is there keeps its place.
    if {[winfo manager $card] eq ""} { place $card -x -4000 -y 0 -width $w -height 420 }
    if {[winfo width $card] != $w && ![motion::grows $card]} { place $card -width $w }
    update idletasks
    # The count does not have the space of 8 above the first line.
    set high [expr {[$card.rows count -update -ypixels 1.0 end] + 10}]
    for {set row 0} {$row < 4} {incr row} {
        set most 0
        foreach c [grid slaves $card -row $row] {
            set pad [dict get [grid info $c] -pady]
            set gaps [expr {[lindex $pad 0] + [lindex $pad end]}]
            if {$row == 2} { if {$c eq "$card.rows"} { incr high $gaps } } else { set most [expr {max($most, $gaps + [winfo reqheight $c])}] }
        }
        if {$row != 2} { incr high [expr {max($most, [grid rowconfigure $card $row -minsize])}] }
    }
    dict set needs $form,$w $high
    return $high
}

# The first line: the words of the line at the top when that opened the report, so
# nothing changes there. A name that the line cut has all its words here.
proc pick::Title {thing} {
    variable card
    variable top
    variable line
    variable index
    variable symbol
    set text [dict get $thing title]
    if {$top && $line && $index == 0 && $symbol eq ""} {
        # The line itself can have the words of the app again by now, such as those
        # about old charts.
        set says [hud::called]
        if {$says ne "" && [string first … $says] < 0} { set text $says }
    }
    $card.title configure -text $text
}

# The form of the card: WIDTH points, and with ON the one that grows out of the line
proc pick::shape {on width} {
    variable card
    variable top
    variable wide
    if {$on == $top && $width == $wide} return
    set wide $width
    if {$on} { form 0 }
    set top $on
    foreach {w class} [list $card small $card.title lined $card.close arrow] { ztk::class $w [expr {$on ? "add" : "remove"}] $class }
    ztk::class $card.title [expr {$on ? "remove" : "add"}] title
    if {$on} {
        # The words and the arrow stand where the line has them.
        grid forget $card.close
        $card.close configure -image icon-arrow0 -width 40 -height 40
        grid rowconfigure $card 0 -minsize [expr {$::hud::size - 1}]
        inset {*}$::pick::insets 1
        grid configure $card.sub -padx $::screen::inside -pady {0 8}
        grid configure $card.rows -padx $::screen::inside -columnspan 3
        grid configure $card.buttons -padx $::screen::inside -pady {16 19}
    } else {
        place forget $card.close
        $card.close configure -image icon-close -width 44 -height 44
        grid $card.close -row 0 -column 1 -columnspan 2 -sticky ne -padx {4 1} -pady {8 0}
        grid rowconfigure $card 0 -minsize 0
        grid configure $card.title -columnspan 1 -padx [list $::screen::inside 0] -pady {8 0}
        grid configure $card.sub -padx $::screen::inside -pady {0 8}
        grid configure $card.rows -padx [list $::screen::inside 8] -columnspan 2
        grid configure $card.buttons -padx $::screen::inside -pady {16 19}
        place forget $card.grab
    }
    # The rows have another width now.
    Fill
}

# The points at the left and at the right of the first line that other parts stand on
proc pick::inset {left right {now 0}} {
    variable card
    variable insets
    if {!$now && $insets eq [list $left $right]} return
    set insets [list $left $right]
    place $card.close -relx 1 -x [expr {-3 - $right}] -y [expr {$::hud::size / 2}] -anchor e
    grid configure $card.title -columnspan 3 -padx [list [expr {$::screen::inside + $left}] [expr {37 + $right}]] -pady 0
}

# The heights of the form at the top: the upper half, and all that has room
proc pick::sizes {half most} {
    variable card
    variable heights [list $half $most]
    variable tall
    if {$most > $half} { place $card.grab -relx .5 -rely 1 -y -5 -anchor s -width 36 -height 4 } else { place forget $card.grab }
    lindex $heights $tall
}

proc pick::stretch {what} {
    variable heights
    variable tall
    if {$what eq "most"} { return [lindex $heights 1] }
    if {$what eq "tall"} { return $tall }
    set tall $what
    lindex $heights $what
}

# The arrow of the first line, PART of its way from down to up
proc pick::arrow {part} {
    variable card
    variable top
    if {$top && [winfo exists $card.close]} { $card.close configure -image icon-arrow[expr {round(8 * $part)}] }
}

# The buttons stand below the rows, or, with ASIDE, beside them. A low window
# has the width for it, and the rows need the height.
proc pick::form {aside} {
    variable card
    variable form
    # Beside the buttons the first column is narrow. The name has the whole width there, but for
    # the cross.
    grid configure $card.title -columnspan [expr {$aside ? 4 : 1}] -padx [list $::screen::inside [expr {$aside ? 60 : 0}]]
    if {$form == $aside} return
    set form $aside
    if {$aside} {
        grid $card.buttons -row 2 -column 3 -columnspan 1 -sticky sew -padx [list 8 $::screen::inside] -pady {0 19}
        grid configure $card.close -columnspan 3
        grid configure $card.sub -columnspan 4
        grid configure $card.rows -pady {0 19}
        grid columnconfigure $card.buttons 0 -minsize 140
    } else {
        grid $card.buttons -row 3 -column 0 -columnspan 3 -sticky ew -padx $::screen::inside -pady {16 19}
        grid configure $card.close -columnspan 2
        grid configure $card.sub -columnspan 3
        grid configure $card.rows -pady 0
        grid columnconfigure $card.buttons 0 -minsize 0
    }
    # The rows have another width now.
    Fill
}

proc pick::Buttons {} {
    variable card
    variable form
    variable things
    variable top
    variable wide
    grid forget $card.next $card.copy
    # A phone of 320 points has no room for the picture beside larger words.
    set bare [expr {($wide < 300 && $::letters::now > 1.2) || [letters::huge]}]
    $card.next configure -compound [expr {$bare ? "none" : "left"}] -image [expr {$bare ? "" : "icon-list"}]
    letters::whole $card.next [expr {$wide - 88}] 17 bold \n
    # Beside "3 more here" the narrow form has room for the picture alone.
    set short [expr {$top && [llength $things] > 1}]
    if {[$card.copy cget -image] eq "icon-chosen"} {
        if {!$short} { $card.copy configure -image icon-copy -text Copied }
    } elseif {[$card.copy cget -text] ne "Copied"} {
        $card.copy configure -text [expr {$short ? "" : "Copy"}]
        ztk::accessible $card.copy -name [expr {$short ? "Copy the report" : ""}]
    }
    # "Copied" is wider than "Copy". Its room is there from the start, so "Next" keeps its size.
    # In a low window the two stand below each other, and the rows need the width.
    set text [$card.copy cget -text]
    set room [expr {$form || $text eq "" ? 0 : 4 + [winfo reqwidth $card.copy] + [font measure [letters 17 bold] Copied] - [font measure [letters 17 bold] $text]}]
    grid columnconfigure $card.buttons 1 -weight [expr {!$short}] -minsize $room
    if {[llength $things] < 2} {
        grid $card.copy -in $card.buttons -row 0 -column 0 -columnspan 2 -sticky ew
    } elseif {$form || (!$short && 2 * ([font measure [letters 17 bold] "Next: 9 of 99"] + 48) > $wide - 52)} {
        grid $card.next -in $card.buttons -row 0 -column 0 -columnspan 2 -sticky ew -pady {0 8}
        grid $card.copy -in $card.buttons -row 1 -column 0 -columnspan 2 -sticky ew
    } else {
        grid $card.next -in $card.buttons -row 0 -column 0 -sticky ew -padx {0 4}
        grid $card.copy -in $card.buttons -row 0 -column 1 -sticky ew -padx {4 0}
    }
    raise $card.next
    raise $card.copy
}

# The parts of an object, as PART TEXT ...
proc pick::Text {thing} {
    set out {}
    foreach n [dict get $thing notes] { lappend out note $n }
    foreach r [dict get $thing rows] { lappend out label [dict get $r label] value [dict get $r value] }
    if {[dict get $thing empty] ne ""} { lappend out note "No more details." }
    if {[dict get $thing footnote] ne ""} { lappend out note [dict get $thing footnote] }
    return $out
}

# The last line of the text is the button of the fold, and its data below it.
proc pick::Source {t source} {
    variable fold
    variable form
    variable wide
    variable card
    # Beside the rows stand the buttons, which are wider with larger text.
    set room [expr {$form ? 520 - 79 - max(140, [winfo reqwidth $card.buttons]) - 36 : $wide - 80}]
    button $t.fold -text [expr {$fold ? "Hide the data of the chart" : "Chart data"}] -font [letters 16 bold] -padx 16 -wraplength [expr {max(90, $room)}] -command pick::Fold
    ztk::class $t.fold add press
    $t insert end \n
    $t window create end -window $t.fold -pady 10
    $t mark set data "end -1 line linestart"
    $t mark gravity data left
    if {!$fold} return
    foreach r $source {
        # A part of another attribute stands below it, a step to the right.
        $t insert end "\n[string repeat "\u2003" [dict get $r depth]][dict get $r label]" raw
        if {[dict get $r value] ne ""} { $t insert end "  [dict get $r value]" raw }
    }
}

proc pick::Fold {} {
    variable fold
    set fold [expr {!$fold}]
    Fill
    # The card gets its new height now, and not with the next press somewhere else.
    screen::layout
}

proc pick::Next {{step 1}} {
    variable things
    variable index
    variable fold 0
    set index [expr {($index + $step) % [llength $things]}]
    Fill
    screen::layout
}

# All of the report: what stands on the card, and the data of the chart, also when
# the person has not opened it.
proc pick::Copy {} {
    variable things
    variable index
    variable card
    variable place
    variable wide
    set thing [dict merge {title "" subtitle "" rows {} notes {} empty "" footnote "" class "" cell "" source {}} [lindex $things $index]]
    set lines [list [dict get $thing title]]
    if {[dict get $thing subtitle] ne ""} { lappend lines [dict get $thing subtitle] }
    lappend lines [::lookout::format position {*}$place]
    foreach n [dict get $thing notes] { lappend lines $n }
    foreach r [dict get $thing rows] { lappend lines "[dict get $r label]: [dict get $r value]" }
    if {[dict get $thing empty] ne ""} { lappend lines "No more details." }
    # A sailor who sends this on says from which chart it is.
    if {[dict get $thing footnote] ne ""} { lappend lines [string map [list \u00a0 " "] [dict get $thing footnote]] }
    # The words of the chart itself, for a person who reports a fault of it.
    lappend lines "" [string trim "[dict get $thing class] [dict get $thing cell]"]
    foreach r [dict get $thing source] { lappend lines [string trimright "[string repeat "  " [dict get $r depth]][dict get $r label]: [dict get $r value]" ": "] }
    while {[lindex $lines end] eq ""} { set lines [lrange $lines 0 end-1] }
    clipboard clear
    clipboard append [join $lines \n]
    # The picture alone gets a check. The word is wider, and would take the room of "Next".
    if {[$card.copy cget -text] eq ""} { $card.copy configure -image icon-chosen; ztk::accessible $card.copy -name Copied } else {
        $card.copy configure -text Copied
        ztk::accessible $card.copy -name ""
    }
    after 1500 [list pick::Copied $card.copy]
}
proc pick::Copied {b} { if {[winfo exists $b]} { $b configure -text Copy -image icon-copy; Buttons } }

proc pick::close {} {
    variable card
    variable turn
    variable symbol ""
    variable next
    variable top
    variable homing [expr {$top && [aim::shows] && $::screen::rests}]
    incr turn
    after cancel $next
    if {![shown]} { set homing 0; return }
    motion::out $card [expr {$top ? "pick::Gone" : ""}]
    if {!$top || ![motion::grows $card]} {
        # `pick::Gone` comes only at the end of a report at the top that grew.
        # Without the edges that move, the chart goes back by itself.
        if {$top} screen::Uncarry
        Unmark
    }
    screen::layout
}

# The report is the line again, and the cross takes the place of the ring.
proc pick::Gone {} {
    variable homing
    variable place
    Unmark
    if {$homing} { set ::hud::back $place }
    set homing 0
    screen::layout
}

proc pick::Unmark {} {
    destroy .mark
    ::lookout::chart unpin report
}
