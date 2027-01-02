# The look of Lookout Marine. Every screen file takes its sizes and colors from here, by name.
# Change a name or a number, and run the command in README.md. Lengths are points.

look Lookout Marine

colors      day      dusk     night    for
  card      #ffffff  #0d1215  #0d1215  "Bars, windows, and rows"
  ground    #eef2f5  #080b0d  #080b0d  "The page behind the rows of the settings"
  ink       #14212b  #a9a08f  #a9a08f  "Words, numbers, and symbols"
  soft      #52616c  #857d70  #857d70  "Units, and the line below a name"
  line      #d9e0e5  #252b2f  #252b2f  "Edges, lines between parts, and a pressed part"
  press     #e6ecf1  #1b2226  #1b2226  "A part under the pointer"
  go        #0b5cad  #7a4a12  #7a4a12  "What is chosen or on"
  keys      #0b5cad  #b98235  #b98235  "The ring around the part that is selected with the keyboard"
  goink     #ffffff  #e0c9a6  #e0c9a6  "Words on the color go"
  warn      #8a4b00  #b98235  #b98235  "Something is old or missing"
  bad       #b3131b  #7a1216  #7a1216  "An alarm"
  badink    #ffffff  #f0c4bc  #f0c4bc  "Words on the color bad"
  calm      #bee6ff  #112234  #112234  "The card of the boat while the screen rests"
  calmink   #22343f  #a9a08f  #a9a08f  "Words on the color calm"

text        size  weight  line  for
  number    24    700     28    "The numbers of the boat"
  title     20    700     28    "The title of a page"
  body      16    600     20    "A row, a button, a position"
  sub       14    400     18    "A unit, and the line below a name"
  label     12    600     16    "The name of a group"

sizes       mouse  finger  for
  bar       38     48      "The height of a bar"
  tool      34     44      "The height of a button in a bar"
  tag       26     28      "The height of a word above a bar"
  touch     40     48      "The height of a button in a list, on a card, and of a row"
  sign      20     20      "A symbol"
  hair      2      2       "From the edge of a bar to its buttons"
  tiny      4      4       "From a name to its list"
  small     8      8       "Inside a window, and from a symbol to its word"
  normal    12     12      "From the edge of a button to its words"
  wide      16     16      "From the edge of a row to its words"
  large     24     24      "Between groups"
  stroke    1      1       "The width of a line"
  ring      3      3       "The width of the ring for the keyboard"
  corner    6      6       "How round each corner is"
  least     60     60      "The smallest width of a word in a choice"
  page      432    432     "The width of a page"

control bar       "At an edge of the window. It covers as little of the chart as it can"
  height bar, pad hair, fill card, edge line

control window    "Opens from a button, touches the bar of that button, and has no shadow"
  pad small, gap 0, fill card, edge line, corner corner

control button    "The same button in the whole app: with a symbol, with words, or with both"
  height touch, pad normal, gap small, corner corner, text body
  state rest     "At rest"        fill none,  ink ink
  state pointer  "Pointer on it"  fill press, ink ink
  state pressed  "Pressed"        fill line,  ink ink
  state focus    "Selected with the keyboard"   fill none,  ink ink, ring keys
  state chosen   "Chosen"         fill go,    ink goink
  state alarm    "An alarm"       fill bad,   ink badink
  state off      "Off"            fill none,  ink soft, fade 60

control row       "One line of a list. It is a button that is as wide as its window"
  as button

control action    "A button on a card. Its edge shows that it is a button"
  height touch, pad normal, gap small, corner corner, text body
  state rest     "At rest"        fill card,  ink ink,   edge line
  state pointer  "Pointer on it"  fill press, ink ink,   edge line
  state pressed  "Pressed"        fill line,  ink ink,   edge line
  state focus    "Selected with the keyboard"   fill card,  ink ink,   edge line, ring keys
  state main     "The answer to a question"  fill go, ink goink, edge go
  state off      "Off"            fill card,  ink soft,  edge line, fade 60

control page      "Opens at the right side, as high as the chart. On a phone, it uses the full width"
  width page, fill ground, edge line

control card      "Rows that belong together. Each row is as high as its content, with 12 points above and below"
  fill card, edge line, corner corner

control switch    "On or off. You can press anywhere on its row"
  width 40, height 24, knob 18
  state on       "On"             fill go,    ink goink
  state off      "Off"            fill soft,  ink card

control choice    "Two to four words. One of them is chosen"
  fill press, pad hair, width least

control steps     "Minus, the value, and plus. At the lowest or highest value, one button is off"
  width 64

control field     "For words or a number. If something is wrong, it says so below the name of the row"
  width 176, pad normal, corner corner
  state rest     "At rest"        fill card,  ink ink,   edge soft
  state pointer  "Pointer on it"  fill press, ink ink,   edge soft
  state focus    "Selected with the keyboard"   fill card,  ink ink,   edge keys, ring keys
  state wrong    "Something is wrong"  fill card, ink ink, edge warn
  state off      "Off"            fill card,  ink soft,  edge line, fade 60

control progress  "How much is done. It does not move when Lookout can't tell how much there is"
  height 6, fill press, done go

control scroll    "Only on a page that is longer than the window"
  width 4, fill soft

control tag       "A word above a bar that says what the button below it shows. It is not a button"
  height tag, pad normal, fill go, corner corner

control popup     "Over the chart, beside the thing that you pressed"
  width 320, fill card, edge line, corner corner, shadow 4 16 25

control message   "One sentence over the chart, with one button. It disappears after 8 seconds, but never when it is about safety"
  fill card, edge line, corner corner, shadow 4 16 25

differ      Ember Lookout Why
  "Corners"          "3"                                   "6"                          "Most corners in Lookout have 6 today"
  "Color"            "Warm gray, with an orange accent"    "White and blue by day, dark with amber at night"  "The colors belong to the chart. At night, white or blue light makes it hard to see in the dark"
  "A button"         "Always an edge and inner shading"   "An edge only on a card, and no shading"  "In a bar, everything is a button, and edges would distract from the chart"
  "The main button"  "Green"                               "The color of what is chosen"  "Green and red are for buoys"
  "Height"           "27, for a mouse"                     "40 with a mouse, 48 with a finger. In a bar 34 and 44"  "A boat moves, and your hand can be wet"
  "Text"             "13"                                  "16, and 14 for the line below"  "You read it from a step away"
  "A switch"         "The same kind"                       "40 by 24"                   "It fits the taller row"
  "A menu"           "A gap of 4 around it"               "Touches the bar with its button"  "You see which button opened it"
  "Shadows"          "Inside each button"                  "Only where something floats over the chart"  "The chart is full of lines, so an edge alone is hard to see"

rules
  contrast ink card 4.5       "Words can be read on a card, in sun and at night"
  contrast soft card 4.5      "So can units"
  contrast goink go 4.5       "So can words on a chosen part"
  contrast ink ground 4.5     "So can the title of a page"
  contrast soft ground 4.5    "So can the name of a group"
  contrast ink press 4.5      "Words under the pointer stay readable"
  contrast warn card 4.5      "A warning can be read"
  contrast badink bad 4.5     "So can an alarm"
  contrast calmink calm 4.5   "So can the numbers while Lookout rests"
  contrast warn calm 4.5      "And a warning above them"
  contrast soft card 3        "The edge of a field and a switch that is off can be seen"
  contrast keys card 3        "The ring of the keys can be seen"
  touch 44                    "A finger finds each button"
  one-line                    "All text of one row stands on one line"
  inside                      "Nothing leaves the window, and nothing is cut"
  same-as-file                "Each real control has the place and the size of this file"
