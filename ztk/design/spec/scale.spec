# The window of the scale, a first small screen for idea B.

screen Scale
  state "Planned. Not in Lookout yet."
  look  look.spec
  for   "Press the scale in the chart bar to open this window. The chosen row is the kind of chart that you see, with its scale now. Press another row to go to its scale. To close the window, press the scale again, press the chart, or press Escape."

size desktop  1280 800   mouse
size tablet   820 1180   finger
size phone    390 720    finger

bar top: at top
  button search: sign search, words "Go to a place", ink soft, text sub, not phone
  button search-sign: sign search, only phone
  button less: sign minus, side center, not phone
  button scale: words "Harbor", more "1:25,000", side center, width 184
  button closer: sign plus, side center, not phone
  button north: sign north, side right, not phone
  button colors: sign day, words "Day", side right, not phone
  button settings: sign settings, words "Settings", side right, not phone
  button settings-sign: sign settings, side right, only phone

window scales: under scale, width 240
  row berthing: words "Berthing", more "1:2,000"
  row harbor: words "Harbor", more "1:25,000"
  row approach: words "Approach", more "1:50,000"
  row coastal: words "Coastal", more "1:150,000"
  row general: words "General", more "1:700,000"
  row other: words "Another scale…"

moment closed  "The window is closed"     hide scales
moment open    "The window is open"   scale chosen, harbor chosen
moment pointer "The pointer is on Approach"  scale chosen, harbor chosen, approach pointer
moment pressed "Approach is pressed"    scale chosen, harbor chosen, approach pressed
moment keys    "Approach is selected with the keyboard"       scale chosen, harbor chosen, approach focus

show open on desktop tablet phone by day
show open on phone by night
draw scales on desktop
draw scales on phone
draw top on phone
compare closed open pointer pressed keys on desktop
