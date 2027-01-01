# The panel of a position: large, to copy it, to send it, or to give it to the phone of
# somebody beside you, whose camera reads the code.
#
#   here::show ?AT?        opens it with the position that the bar shows, or that it
#                          showed when `here::Now` gave AT
#   here::shown            1 while it is open
#
# The position in the panel stands still, with its time: a code that changed while a
# camera looks at it could not be read, and what a person sends is what they saw.

namespace eval here {
    # {TEXT LON LAT}
    variable at {}
}

proc here::shown {} { expr {$::goto::kind eq "here" && [motion::here .goto]} }
# The bar has another position. The panel keeps the one that it opened with.
proc here::Again {} {}

# The place as a link that the camera of a phone opens in its maps (RFC 5870). The code
# needs no network.
proc here::Link {} { variable at; lassign $at - lon lat; format geo:%.6f,%.6f $lat $lon }
proc here::Web {} { variable at; lassign $at - lon lat; format https://maps.google.com/?q=%.6f,%.6f $lat $lon }

# {TEXT LON LAT CROSS} of the position that the bar shows, or nothing
proc here::Now {} {
    set text [hud::written]
    if {$text eq ""} return
    set place [::lookout::parse position $text]
    set cross [expr {$::hud::where ne ""}]
    if {!$cross} { set now [::lookout::boat position]; set place [list [dict get $now lon] [dict get $now lat]] }
    list $text {*}$place $cross
}

proc here::show {{now ""}} {
    variable at
    if {[shown]} { goto::close; return }
    if {$now eq ""} { set now [Now] }
    if {$now eq ""} return
    lassign $now text - - cross
    set at [lrange $now 0 2]
    page::close
    goto::close
    set ::goto::kind here
    set w .goto
    frame $w
    ztk::class $w add card
    label $w.title -text [expr {$cross ? "Position of the cross" : "Position of the boat"}] -justify left
    button $w.close -image icon-close -width 44 -height 44 -command goto::close
    ztk::accessible $w.close -name "Close the position"
    label $w.at -text [hud::Table $text] -justify left
    label $w.when -text "At [clock format [clock seconds] -format %H:%M:%S]"
    foreach {part class} {title title at here when sub} { ztk::class $w.$part add $class }
    grid $w.title -row 0 -column 0 -sticky w -padx [list $::screen::inside 8] -pady {15 8}
    grid $w.close -row 0 -column 1 -sticky ne -padx [list 0 $::screen::inside] -pady {15 8}
    grid $w.at -row 1 -column 0 -columnspan 2 -sticky w -padx $::screen::inside
    grid $w.when -row 2 -column 0 -columnspan 2 -sticky w -padx $::screen::inside -pady {4 8}
    # A window with little height has no room for the code.
    if {[winfo height .] >= 480} {
        set size [llength [set m [qr::matrix [Link]]]]
        # The code needs a white edge of four modules, also at night.
        set each [expr {max(3, 168 / ($size + 8))}]
        set all [expr {$each * ($size + 8)}]
        canvas $w.code -width $all -height $all -highlightthickness 0 -borderwidth 0 -background white
        qr::draw $w.code 0 0 $each [Link] black white
        ztk::accessible $w.code -role image -name "Code to open this place on a phone"
        label $w.how -text "Scan it with a phone to open this place in its map." -justify left
        ztk::class $w.how add sub
        grid $w.code -row 3 -column 0 -columnspan 2 -sticky w -padx 8
        grid $w.how -row 4 -column 0 -columnspan 2 -sticky w -padx $::screen::inside -pady {4 0}
    }
    frame $w.do
    ztk::class $w.do add clear
    button $w.do.copy -text Copy -image icon-copy -compound left -command here::Copy
    pack $w.do.copy -side left -expand 1 -fill x
    ztk::class $w.do.copy add press
    if {[ztk::has share::sheet]} {
        button $w.do.share -text Send -command here::Send
        ztk::class $w.do.share add main
        pack $w.do.share -side left -expand 1 -fill x -padx {8 0}
    }
    grid $w.do -row 5 -column 0 -columnspan 2 -sticky ew -padx $::screen::inside -pady {15 19}
    grid columnconfigure $w 0 -weight 1
    screen::layout
    focus $w.do.copy
}

proc here::Copy {} { variable at; goto::close; chart::CopyText [lindex $at 0] }

proc here::Send {} {
    variable at
    if {[catch { ztk::share::sheet show -text "[lindex $at 0]\n[Web]" -parent .goto.do.share } why]} { screen::note "This did not open: $why" 1 }
}
