# Files that are no charts and damaged ones, for broken.sh:
#     lookout make-broken.tcl DIR CELL.000 CHART.pmtiles
source [file join [file dirname [info script]] files.tcl]
lassign $argv to cell ready
set data [made::read $cell]
set tiles [made::read $ready]
set letter "This is a letter, and no chart.\n"
proc third {data} { string range $data 0 [expr {[string length $data] / 3 - 1}] }
set noise [binary format c* [lmap i [lseq 60000] { expr {$i * 73 % 251} }]]
set whole [made::zip [list ENC_ROOT/US3CU1EF.000 $data] 1]
# The factor of the coordinates, 10,000,000, with one byte damaged: 22 degrees north
# comes out as more than 90, so all of the chart lies outside of the world.
set at [string first \x80\x96\x98\x00 $data]
if {$at < 0} { error "the factor of the coordinates is not in $cell" }
set away [string replace $data $at+2 $at+2 \x20]
foreach {name body} [list \
    good/US3CU1EF.000 $data \
    gap/US3CU1EF.000 $data \
    gap/US3CU1EF.001 $letter \
    bad/text.000 $letter \
    bad/empty.000 "" \
    bad/half.000 [third $data] \
    bad/noise.000 $noise \
    bad/away.000 $away \
    bad/letter.pdf "%PDF-1.4\nnothing\n%%EOF\n" \
    bad/photo.jpg "\xff\xd8\xff\xe0[string repeat \0 5000]" \
    bad/empty.pmtiles "" \
    bad/text.pmtiles [string repeat $letter 9] \
    bad/half.pmtiles [third $tiles] \
    bad/head.pmtiles [string range $tiles 0 59] \
    bad/text.kap $letter \
    bad/text.mbtiles [string repeat $letter 40] \
    bad/text.zip $letter \
    "bad/My letter \u00e4 \[1\].000" "no chart" \
    folder/letter.txt "no chart" \
    bad/letters.zip [made::zip {letter.txt "no chart"}] \
    bad/half.zip [string range $whole 0 [expr {[string length $whole] / 2 - 1}]] \
    mix/good.zip $whole \
    mix/cut.zip [third $whole] \
    mix/empty.zip "" \
    mix/photos.zip [made::zip {photo.jpg "no chart"}] \
    bad/list.mbtiles [made::database {a b {}}] \
    bad/out.zip [made::zip [list ../../../US3CU1EF.000 $data]] \
] { made::put $to/$name $body }
# The last one has a name that leaves the folder, and the one before is a database
# with no picture.
file mkdir $to/nothing
exit
