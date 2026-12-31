# The Golden Gate, with the charts of California: the pictures of the first pages.
# Each other scene needs the charts of Maryland, so guide.sh runs this one and
# `bay-alarm` only when they are named.
# At 1:21,500 the most detailed charts of the bay are there, and the app has no
# warning: from 1:22,000 on it says "Zoom in", and closer than 1:21,000 "past the
# survey". The first step comes from far out, so no older warning is left.
go 37.8165 -122.4800 60000
go 37.8165 -122.4800 21500
take chart
size tall
# Further south the land has a straight edge, where two charts of NOAA meet.
go 37.8330 -122.4860 21500
take chart-tall
# The same water on a tablet and on a phone, for the page of the app on the website
# of beetlebug. `chart` is the computer there.
foreach {size lat lon} {tablet 37.8270 -122.4850 phone 37.8165 -122.4840} { size $size; go $lat $lon 21500; take device-$size }
size desktop
go 37.8165 -122.4800 21500
screen::scheme night
take night
screen::scheme day
# The picture of a shared link: 2 to 1, as GitHub and the apps of messages show
# it. docs/pictures.sh makes share.jpg of 1280 x 640 from it.
size share
go 37.8165 -122.4780 21500
take share
size desktop
# A report leaves its ring on the chart, so the pictures with a clean one are above.
report 37.8150 -122.4800 21500 "depth area" report
