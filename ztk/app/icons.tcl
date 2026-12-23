# The icons of the app, as image `icon-NAME`. They take the color of the text of
# their widget. A name with no "icon-" would hide a command, such as `list`.

foreach {name data} {
    plus "M12 5v14M5 12h14"
    minus "M5 12h14"
    charts "M3 6l6-2.5l6 2.5l6-2.5v14.5l-6 2.5l-6-2.5l-6 2.5zM9 3.5v14.5M15 6v14.5"
    night "M20 14.5a8.5 8.5 0 1 1-10.5-10.5a7 7 0 0 0 10.5 10.5z"
    day "M12 8a4 4 0 1 0 0 8a4 4 0 0 0 0-8M12 2v2.5M12 19.5v2.5M2 12h2.5M19.5 12h2.5M5 5l1.7 1.7M17.3 17.3l1.7 1.7M5 19l1.7-1.7M17.3 6.7l1.7-1.7"
    boat "M12 2.5c3.5 4 4.5 8 4.5 12v6.5h-9v-6.5c0-4 1-8 4.5-12z"
    close "M6 6l12 12M18 6L6 18"
    copy "M8 8h12v12h-12zM4 16v-12h12"
    list "M4 7h16M4 12h16M4 17h16"
} { image create icon icon-$name -data $data -size 26 -stroke 2 -viewbox {0 0 24 24} }
image create icon icon-clock -data "M12 3a9 9 0 1 0 0 18a9 9 0 0 0 0-18M12 7v5l3.5 2" -size 14 -stroke 2.5 -viewbox {0 0 24 24}
image create icon icon-north -data "M12 3l5 16l-5-3.5l-5 3.5z" -size 26 -stroke 2 -viewbox {0 0 24 24}
