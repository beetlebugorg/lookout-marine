# At anchor, and the anchor holds. A report leaves its ring on the chart, so it
# comes last.
anchor
go 38.97545 -76.46790 2400
wait 0 13000
take anchor-swing
screen::scheme night
take anchor-night
screen::scheme day
::lookout::marker remove 1 -command list
go 38.9752 -76.4665 13000
take anchor-overview
go 38.9750 -76.4640 5000
take anchor-lines
go 38.97545 -76.46790 2400
hold::at 500 330
wait 0 700
take anchor-marker
hold::close
report 38.97605 -76.46370 7000 "anchoring prohibited" anchor-prohibited
