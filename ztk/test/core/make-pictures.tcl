# Pictures of charts of one color for pictures.sh:
#     lookout make-pictures.tcl DIR
# DIR/folder has three files: Bing (red) and Esri (green) over Annapolis, and
# Google (red) over Baltimore. DIR/sheet.kap is a small chart sheet at sea.
source [file join [file dirname [info script]] files.tcl]
lassign $argv to
foreach {name color place} {
    Annapolis_Bing {230 20 20} {-76.54 38.93 -76.40 39.02}
    Annapolis_Esri {20 200 20} {-76.54 38.93 -76.40 39.02}
    Baltimore_Google {230 20 20} {-76.60 39.24 -76.50 39.30}
} { made::mbtiles $to/folder/$name.mbtiles $color {*}$place }

set sheet {BSB/NA=TEST SHEET,NU=1,RA=64,64,DU=254
KNP/SC=50000,GD=WGS84,PR=MERCATOR
CED/SE=01,RE=02,ED=07/04/1999
DTM/0,0
IFM/4
RGB/1,255,0,0
RGB/2,0,0,255
REF/1,0,0,41.1000000,-70.0000000
REF/2,63,0,41.1000000,-69.9000000
REF/3,0,63,41.0000000,-70.0000000
REF/4,63,63,41.0000000,-69.9000000
PLY/1,41.1000000,-70.0000000
PLY/2,41.1000000,-69.9000000
PLY/3,41.0000000,-69.9000000
PLY/4,41.0000000,-70.0000000
}
append sheet "\x1a\0\x04"
# Runs of eight points: (color << 3) | 7
for {set y 0} {$y < 64} {incr y} {
    append sheet [binary format cc*c $y [lmap x [lseq 0 to 56 by 8] { expr {(($x < 32) == ($y < 32) ? 1 : 2) << 3 | 7} }] 0]
}
made::put $to/sheet.kap $sheet
exit
