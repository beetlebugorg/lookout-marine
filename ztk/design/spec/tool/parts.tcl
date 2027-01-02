# Made-up screens that show each control in each state.
# The button in each state, one row for each
proc buttonText {L} {
    set states [dict get $L control button states]; set y 0; set h [expr {56 * [dict size $states]}]
    set t "screen Button\nsize mouse 420 $h mouse\nsize finger 420 $h finger\n"
    dict for {s -} $states {
        append t "plain $s: top [expr {$y + 4}]\n  button a$s: sign settings, state $s\n  button b$s: sign settings, words \"Settings\", state $s\n  button c$s: words \"Harbor\", more \"1:25,000\", state $s\n"; incr y 56
    }
    return $t
}
# One screen with each control in each state
proc partsText {L} {
    set t "screen Parts\nsize mouse 432 900 mouse\nsize finger 432 900 finger\nmoment open \"All\"\npage page: title \"Parts\"\n  card a\n"
    foreach s {rest pointer pressed focus main off} { append t "  row a$s: words \"[dict get $L control action states $s for]\", press b$s \"Check now\", state $s\n" }
    append t "  card b\n  row value: words \"Theme\", value \"Original\", end next\n  row switch-on: words \"Lights\", below \"Such as Fl G 4s\", switch on\n  row switch-off: words \"Simple symbols\", switch off\n  row switch-keys: words \"Has the keys\", switch on, state focus\n"
    append t "  row choice: words \"Colors\", choice Day Dusk Night, at Day\n  row steps: words \"Symbols and text\", steps \"100 %\"\n  row progress: words \"2,310 of 6,840 charts\", below \"0.6 of 1.9 GB\", done 34\n  card c\n"
    foreach {s v} {rest "Annapolis" focus "38° 58.2" wrong "98° 58.2" off "None"} {
        append t "  row field-$s: words \"[expr {$s eq "rest" ? "A field" : $s eq "focus" ? "While typing" : $s eq "wrong" ? "Latitude" : "Off"}]\", [expr {$s eq "wrong" ? "below \"Up to 90\", belowink warn, " : ""}]field \"$v\", state $s\n"
    }
    return $t
}
# What lies over the chart: the window of a button, a pop-up, and a message
proc floatText {} {
    return {screen Float
size mouse 900 360 mouse
size finger 900 360 finger
moment open "All" colors chosen, day chosen, night-row pointer
bar top: at top
  button search: sign search, words "Go to a place", ink soft, text sub
  button colors: sign day, words "Day", side right
  button settings: sign settings, words "Settings", side right
window menu: under colors, width 200
  row day: words "Day"
  row dusk: words "Dusk"
  row night-row: words "Night"
popup pop: at 40 66, title "Marker"
  row where: words "38° 58.212' N  76° 27.978' W", below "1.2 nautical miles, 048°"
  pair what: first rename "Rename", second remove "Remove"
message said: at 40 294, words "The marker is removed.", press undo "Undo"
}
}
