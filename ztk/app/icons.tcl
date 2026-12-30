# The icons of the app, as image `icon-NAME`. They take the color of the text of
# their widget. A name with no "icon-" would hide a command, such as `list`.

foreach {name data} {
    plus "M12 5v14M5 12h14"
    minus "M5 12h14"
    charts "M3 6l6-2.5l6 2.5l6-2.5v14.5l-6 2.5l-6-2.5l-6 2.5zM9 3.5v14.5M15 6v14.5"
    night "M20 14.5a8.5 8.5 0 1 1-10.5-10.5a7 7 0 0 0 10.5 10.5z"
    day "M12 8a4 4 0 1 0 0 8a4 4 0 0 0 0-8M12 2v2.5M12 19.5v2.5M2 12h2.5M19.5 12h2.5M5 5l1.7 1.7M17.3 17.3l1.7 1.7M5 19l1.7-1.7M17.3 6.7l1.7-1.7"
    boat "M12 2.5c3.5 4 4.5 8 4.5 12v6.5h-9v-6.5c0-4 1-8 4.5-12z"
    noboat "M12 2.5c3.5 4 4.5 8 4.5 12v6.5h-9v-6.5c0-4 1-8 4.5-12zM3.500 5l17 15"
    signal "M12 13a1.500 1.500 0 1 0 0-3a1.500 1.500 0 0 0 0 3M12 13v8M8 15.500a5.700 5.700 0 0 1 0-8M16 7.500a5.700 5.700 0 0 1 0 8M5 18.500a10 10 0 0 1 0-14M19 4.500a10 10 0 0 1 0 14"
    close "M6 6l12 12M18 6L6 18"
    copy "M8 8h12v12h-12zM4 16v-12h12"
    alarm "M8 2.5h8l5.500 5.500v8l-5.500 5.500h-8l-5.500-5.500v-8zM12 7v6M12 16.500v.2"
    warning "M12 3.500l9.500 16.500h-19zM12 10v4.500M12 17.300v.2"
    notice "M12 3a9 9 0 1 0 0 18a9 9 0 0 0 0-18M12 11v5.500M12 7.500v.2"
    back "M15 5l-7 7l7 7"
    next "M9 5l7 7l-7 7"
    settings "M4 7h9M17 7h3M4 17h3M11 17h9M15 5a2 2 0 1 0 0 4a2 2 0 0 0 0-4M9 15a2 2 0 1 0 0 4a2 2 0 0 0 0-4"
    place "M12 21.5c-4.500-5-7-8.500-7-12a7 7 0 0 1 14 0c0 3.500-2.500 7-7 12zM12 7a2.500 2.500 0 1 0 0 5a2.500 2.500 0 0 0 0-5"
    ships "M3 14h18l-2.500 6h-13zM7 14v-5h7l3 5M10 9v-4.500"
    fit "M4 9v-5h5M15 4h5v5M20 15v5h-5M9 20h-5v-5M9 9h6v6h-6z"
    full "M4 9v-5h5M15 4h5v5M20 15v5h-5M9 20h-5v-5"
    scale "M3 8.500h18v7h-18zM7.500 8.500v3M12 8.500v4M16.500 8.500v3"
    change "M3 13h18v7h-18zM9 13v7M15 13v7M12 9.500v-7M9 5l3-3l3 3"
    list "M4 7h16M4 12h16M4 17h16"
    text "M5 7v-2.500h14v2.500M12 4.500v15M9 19.500h6"
    depth "M3 8c3-3 6 3 9 0s6 3 9 0M3 14c3-3 6 3 9 0s6 3 9 0M12 18.500v3"
    plug "M8 3v5M16 3v5M5 8h14v4a7 7 0 0 1-14 0zM12 19v3"
    search "M10.500 4a6.500 6.500 0 1 0 0 13a6.500 6.500 0 0 0 0-13M15.500 15.500l5 5"
    up "M12 3l5 16l-5-3.5l-5 3.5z"
    course "M12 21v-17M6.500 9.500l5.500-5.500l5.500 5.500"
    heading "M12 2.5c3.5 4 4.5 8 4.5 12v6.5h-9v-6.5c0-4 1-8 4.5-12z"
} { image create icon icon-$name -data $data -size 26 -stroke 2 -viewbox {0 0 24 24} }
# The arrow of the line at the top, from down (0) to up (8). A `transform` would turn
# it too, but with one each picture of the whole window took eight times as long.
for {set n 0} {$n <= 8} {incr n} {
    set y [expr {9 + 6 * $n / 8.0}]
    image create icon icon-arrow$n -data "M5 ${y}L12 [expr {16 - $n}]L19 $y" -size 26 -stroke 2 -viewbox {0 0 24 24}
}
image create icon icon-clock -data "M12 3a9 9 0 1 0 0 18a9 9 0 0 0 0-18M12 7v5l3.5 2" -size 14 -stroke 2.5 -viewbox {0 0 24 24}
# The cross of the chart, beside its position in a narrow window
image create icon icon-cross -data "M12 2v7M12 15v7M2 12h7M15 12h7" -size 15 -stroke 3 -viewbox {0 0 24 24}
image create icon icon-north -data "M12 3l5 16l-5-3.5l-5 3.5z" -size 26 -stroke 2 -viewbox {0 0 24 24}
image create icon icon-more -data "M5 12a.5.5 0 1 0 .01 0M12 12a.5.5 0 1 0 .01 0M19 12a.5.5 0 1 0 .01 0" -size 26 -stroke 3.5 -viewbox {0 0 24 24}
# The signs of a state: a full dot, and a ring
image create icon icon-dot -data "M12 9a3 3 0 1 0 0 6a3 3 0 0 0 0-6" -size 16 -stroke 6 -viewbox {0 0 24 24}
image create icon icon-ring -data "M12 5a7 7 0 1 0 0 14a7 7 0 0 0 0-14" -size 16 -stroke 3 -viewbox {0 0 24 24}
image create icon icon-layers -data "M12 4l8.500 4.500l-8.500 4.500l-8.500-4.500z M3.500 13.500l8.500 4.500l8.500-4.500" -size 24 -stroke 2 -viewbox {0 0 24 24}
image create icon icon-checked -data "M5 12.500l4.500 4.500l9.500-10" -size 20 -stroke 3 -viewbox {0 0 24 24}
image create icon icon-check -data "M6 12.500l4 4l8-9" -size 16 -stroke 3 -viewbox {0 0 24 24}
# A star, and a full one: an icon has only lines, so smaller stars fill it.
apply {{} {
    set one {}
    foreach {x y} {12 3.5 14.6 9 20.6 9.8 16.2 14 17.3 20 12 17.1 6.7 20 7.8 14 3.4 9.8 9.4 9} { lappend one [expr {$x - 12}] [expr {$y - 12.4}] }
    foreach {name sizes} {star 1 starred {1 0.78 0.56 0.34 0.12}} {
        set data ""
        foreach k $sizes {
            set at M
            foreach {x y} $one { append data $at [format "%.2f %.2f" [expr {12 + $k * $x}] [expr {12.4 + $k * $y}]]; set at L }
            append data z
        }
        image create icon icon-$name -data $data -size 26 -stroke 1.8 -viewbox {0 0 24 24}
    }
}}
# As high as the picture of a chart, for a tile that has none
foreach {name data} {charts "M3 6l6-2.5l6 2.5l6-2.5v14.5l-6 2.5l-6-2.5l-6 2.5zM9 3.5v14.5M15 6v14.5" plus "M12 5v14M5 12h14"} {
    image create icon icon-tile$name -data $data -size 72 -stroke 2 -viewbox {-18 -18 60 60}
}
image create icon icon-chosen -data "M5 12.500l5 5l9-11" -size 26 -stroke 3 -viewbox {0 0 24 24}
# With an image, a size is in points. With none, it is in letters.
image create photo icon-none -width 16 -height 16
