# The look of Lookout Marine. Every screen file takes its sizes and colors from here, by name.
# Change a name or a number, and run the command in README.md. Lengths are points.

look Lookout Marine

colors      day      dusk     night    for
  card      #ffffff  #0d1215  #0d1215  "Bars, windows, and rows"
  ground    #eef2f5  #080b0d  #080b0d  "The page behind the rows of the settings"
  ink       #14212b  #a9a08f  #a9a08f  "Words, numbers, and signs"
  soft      #52616c  #857d70  #857d70  "Units, and the line below a name"
  line      #d9e0e5  #252b2f  #252b2f  "Edges, lines between parts, and a pressed part"
  press     #e6ecf1  #1b2226  #1b2226  "A part under the pointer"
  go        #0b5cad  #7a4a12  #7a4a12  "What is chosen or on"
  keys      #0b5cad  #b98235  #b98235  "The ring around the part that has the keys"
  goink     #ffffff  #e0c9a6  #e0c9a6  "Words on go"
  warn      #8a4b00  #b98235  #b98235  "Something is old or missing"
  bad       #b3131b  #7a1216  #7a1216  "An alarm"
  badink    #ffffff  #f0c4bc  #f0c4bc  "Words on bad"

text        size  weight  for
  number    24    700     "The numbers of the boat"
  title     20    700     "The title of a page"
  body      16    600     "A row, a button, a position"
  sub       14    400     "A unit, and the line below a name"
  label     12    600     "The name of a group"

sizes       mouse  finger  for
  bar       44     52      "The height of a bar"
  touch     40     48      "The height of a button and a row"
  sign      20     20      "A sign"
  hair      2      2       "From a bar to its buttons"
  tiny      4      4       "From a name to its list"
  small     8      8       "Inside a window, and from a sign to its word"
  normal    12     12      "From the edge of a button to its words"
  wide      16     16      "From the edge of a row to its words"
  large     24     24      "Between groups"
  stroke    1      1       "A line"
  ring      3      3       "The focus ring"
  corner    6      6       "Every corner"

control bar       "Stands at an edge of the window, and never covers the chart more than it must"
  height bar, pad hair, fill card, edge line

control window    "Opens from the button that was pressed, touches its bar, and has no shadow"
  pad small, gap 0, fill card, edge line, corner corner

control button    "One button for the whole app, with a sign, with words, or with both"
  height touch, pad normal, gap small, corner corner, text body
  state rest     "At rest"        fill none,  ink ink
  state pointer  "Pointer on it"  fill press, ink ink
  state pressed  "Pressed"        fill line,  ink ink
  state focus    "Has the keys"   fill none,  ink ink, ring keys
  state chosen   "Chosen"         fill go,    ink goink
  state off      "Off"            fill none,  ink soft, fade 60

control row       "One line of a list. It is a button as wide as its window"
  as button

rules
  contrast ink card 4.5       "Words can be read on a card, in sun and at night"
  contrast soft card 4.5      "So can units"
  contrast goink go 4.5       "So can words on a chosen part"
  contrast keys card 3        "The ring of the keys can be seen"
  touch 44                    "A finger finds each button"
  one-line                    "All text of one row stands on one line"
  inside                      "Nothing leaves the window, and nothing is cut"
  same-as-file                "Each real control has the place and the size of this file"
