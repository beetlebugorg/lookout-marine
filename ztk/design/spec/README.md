# The look of Lookout, and each screen, as text

A `.spec` file says how a part of Lookout looks. One command makes a PDF of it, with the measures drawn on pictures of real controls. Nothing here is in the app yet. A screen is built when Jeremy calls its PDF done.

| File | What it says |
|---|---|
| `look.spec` | The colors by day, at dusk, and at night, the text sizes, the spaces, each control in each state, and the rules |
| `scale.spec` | One screen: the window of the scale |

## Make the PDF

```sh
ZTK=ztk CHROMIUM=chromium FONT=../ztk/assets/fonts/InterVariable.ttf ./make.sh FOLDER
```

`FOLDER` gets `look.pdf`, `scale.pdf`, and the pictures. With a name, such as `./make.sh FOLDER scale.spec`, it makes only that one. It needs ztk, Chromium, and `pdfinfo` of Poppler.

## Change a file

- A line that begins at the left starts a part, and the lines with two spaces belong to it. A `#` begins a remark.
- A screen takes its sizes and colors from `look.spec` by name. Change a number there, and each screen changes.
- A button is `button NAME: sign SIGN, words "WORDS", more "WORDS", side left | center | right, not SIZE, only SIZE`.
- `moment` names a state of the screen, `show` draws the whole window, `draw` draws one part with all its measures, and `compare` puts moments side by side.

## What the program checks

It ends with 1 and the word FAIL when one of these is not true:

- Each pair of colors has its contrast, by day, at dusk, and at night
- Each real control has the place and the size that the file gives
- All text of one row stands on one line, and no word is cut
- Nothing leaves the window, and a finger has at least 44
- No page of the PDF is cut

## How it works

`tool/read.tcl` reads the files, `tool/real.tcl` places real controls of ztk and measures them, and `tool/draw.tcl` draws the measures. `tool/make.tcl` puts them together.
