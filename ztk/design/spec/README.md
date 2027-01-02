# The look of Lookout, and each screen, as text

A `.spec` file says how a part of Lookout looks. One command makes a PDF of it, with the measures drawn on pictures of real controls. Nothing here is in the app yet. A screen is built when Jeremy calls its PDF done.

| File | What it says |
|---|---|
| `look.spec` | The colors by day, at dusk, and at night, the text sizes, the spaces, each control in each state, and the rules |
| `scale.spec` | One screen: the window of the scale |
| `charts.spec` | One screen: the page Charts, with each of its states |
| `boat-bar.spec` | The two bars: the chart bar at the top, and the boat bar at the foot, also when the position is lost, a person is in the water, or the AIS hears nothing |

## Make the PDF

```sh
ZTK=ztk CHROMIUM=chromium FONT=../ztk/assets/fonts/InterVariable.ttf ./make.sh FOLDER
```

`FOLDER` gets a PDF for each file, and the pictures. With a name, such as `./make.sh FOLDER scale.spec`, it makes only that one. It needs ztk, Chromium, and `pdfinfo` of Poppler.

## Make the pages

```sh
ZTK=ztk tool/web.py FOLDER
```

Open `FOLDER/index.html`. Each screen has a page with each device, each moment, day and night, and the measures of each part. It needs ztk, and Python with Pillow. A full run takes about two minutes. `--pages` after `FOLDER` makes only the pages again, from what the last run measured. Nothing that it makes is committed.

The words of a page come from its `.spec` file. The line `state` below `screen` says what is built: `state "Planned. Not in Lookout yet."`. The first page, the box at the top, and the page "How it is checked" have their words in `tool/web.py`. A new screen gets its address and its name in `PAGES` there.

## Change a file

- A line that begins at the left starts a part, and the lines with two spaces belong to it. A `#` begins a remark.
- A screen takes its sizes and colors from `look.spec` by name. Change a number there, and each screen changes.
- A button is `button NAME: sign SIGN, words "WORDS", more "WORDS", side left | center | right, not SIZE, only SIZE`.
- `size NAME WIDTH HEIGHT mouse | finger "DEVICE": inset TOP RIGHT FOOT LEFT, notch X Y WIDTH HEIGHT, round CORNER, clock, device KIND, like SIZE`. An inset is what the device takes at the edge: a page, a window, and a card stay inside it. `notch` is the island, the notch, or the hole itself, and `round` is the corner of the glass. With `clock` the system shows its clock at the top, and a bar stands below it. Without `clock`, and with a mouse, a bar at the top stands beside the notch. KIND is `island`, `notch`, `hole`, `none`, `tablet`, or `mac`, with `side` or `buttons` after it, and only says how the device is drawn over the picture. With `like phone` all that is said for `phone` holds for this size too.
- `devices MOMENT on SIZE ...` shows one moment on each device, and a table of what each takes.
- A page has cards, and the lines after a `card NAME` are its rows: `row NAME: words "WORDS", below "MORE WORDS"`. At its right end a row can have `end SIGN`, `value "WORDS"`, `press NAME "WORDS"`, `then NAME "WORDS"`, `switch on`, `steps "VALUE"`, `choice WORD WORD, at WORD`, or `field "WORDS"`. `done 34` draws the bar of progress.
- A bar has buttons and numbers: `number NAME: label "WORDS", value "5.2", room "00.0", unit "kn"`. `room` is the longest text that can come, so nothing moves. `age "40 s"` says that the number is old, and it leaves first when there is no room. `width 184` gives a button a fixed width. On the narrowest phone it gives up to 12 of it. `fill 180` gives a button all the room that the others leave, and at most 180, and its words are cut to fit. `done 40` draws a thin line at the foot of a button, as long as its share, and `lead "WORDS"` puts small words before its sign.
- `two SIZE` after a bar gives it two lines of text on that size, and `lines "ONE" "TWO"` are the two lines of a button.
- `hang NAME: under BAR, wide SIZE` has rows that hang from a bar: `strip NAME: sign SIGN, words "WORDS"`. `tag NAME: words "WORDS"` in a hang `above BAR` is a word that stands on a bar. `mark NAME: at X Y` is the cross on the chart, and for a finger it stands in the middle. `float NAME: at foot right` or `at X Y` has buttons and numbers that float over the chart, and `calm` gives them the colors of the rest.
- `ruler NAME: words "200 m", long 30` is the line on the chart that shows a distance, at the right end above the bar at the foot. `state alarm` after a `strip` makes it red. `window NAME: above BUTTON` opens over the bar at the foot, and a row with `spare NUMBER` is there only while the bar has no room for that number. A row of a window can have `value "WORDS"`, `switch on`, or a second line with `below "WORDS"` too. When a bar has too little room, its last number disappears first, so the number that has to stay comes first.
- `picture NAME` puts a small picture before the words of a row.
- `table "TITLE" "HEAD" "HEAD"` writes what no picture shows, one line for each row.
- `pair` is two buttons as wide as the card, and `answers` the two below a question. `label` stands above a card, and `note` below it.
- A label with `high` is as high as a button. `menu NAME` puts a button with three dots at its right end, and `menu NAME: of BUTTON` has the rows that it opens.
- `when MOMENT ...` shows a row only in these moments, and `unless MOMENT ...` in all others.
- `moment` names a state of the screen, `show` draws the whole window, `draw` draws one part with all its measures, and `compare` puts moments side by side. `compare CARD: MOMENT ...` shows one card in each of them, and `compare top: ...` or `compare foot: ...` one edge of the window. `draw PART on SIZE at MOMENT` takes another moment than `open`.

## What the program checks

It ends with 1 and the word FAIL when one of these is not true:

- Each pair of colors has its contrast, by day, at dusk, and at night
- Each real control has the place and the size that the file gives
- All text of one row stands on one line, or on one of the two lines of a bar with two, and no word is cut
- No button, number, or word of a bar stands under the notch, under the clock, or in a round corner, and a blue or red button has at least 2 to the glass. Nothing else stands in an inset. Nothing covers its neighbor. A button with a fixed `width` stands at the same place in each moment, give or take 4. This is counted for each moment on each size, also where no picture is made
- Nothing leaves the window, no text runs into a button, and a finger has at least 44. A page may be longer than the window, and then the program says that it scrolls
- No page of the PDF is cut

## How it works

`tool/read.tcl` reads the files, `tool/real.tcl` places real controls of ztk and measures them, `tool/page.tcl` has the parts of a page, and `tool/draw.tcl` draws the measures. `tool/check.tcl` takes each picture and checks the rules, and `tool/parts.tcl` has the made-up screens for the look. `tool/make.tcl` puts them together. For the pages, `tool/web.tcl` writes the same measures as JSON with pictures on a clear ground, `tool/web.py` makes the pages from them, and `tool/web/` has their style and the viewer.
