# Lookout with prepared charts, for a board with no operating system

The screens of the app (`../app`) on ztk alone, with no core. `cards.tcl` shows tiles that tile57 drew before, and gives `lookout::view` and `lookout::chart`. For all other commands the stand-in of the tests (`../test/core.tcl`) says that nothing is connected.

**It is a first try, and not for navigation:** there is no report of an object, no safety depth of one's own, and no position.

1. Draw the charts: build `dump.c` with the header and the library of tile57, then run `exact.py FOLDER`. FOLDER holds `bk-base17`, the charts of NOAA after `tile57 bake`. The tiles go to `pack/charts`, with the exact colors.
2. Put `main.tcl`, `cards.tcl`, `ask.tcl`, `../test/core.tcl`, `../test/app/standin.tcl`, and the folder `../app` into `pack`. `main.tcl` reads the list of the files from `app/main.tcl`, and the stand-in is the one of the tests, so the board has the screens of the day.
3. `ztk --headless --allow file,channels,exec,clock,event tools/pi-app.tcl pack lookout.zip clock,event,channels,file` in ztk writes the app.
4. `zig build pi -Dpi-fast=true -Dpi-app=lookout.zip` in ztk builds the image. The board takes an image of at most 48 MB over Wi-Fi.

## With a drawn chart

`drawn.tcl` shows a chart of shapes in the place of the prepared pictures: a region of `tile57 drawing --area`. It is sharp at each zoom, and it has day, dusk, and night in one file. It gives the same commands as `cards.tcl`.

1. `tile57 drawing FOLDER --area -76.60,38.85,-76.35,39.05 --zooms 11-16 -o pack/chart.t57` writes the chart, with the depth numbers and the rest of the display category "other". The chart of the board always has them. Do not use `--no-other`, which leaves them out.
2. Put `drawn.tcl` into `pack`, and `tools/drawing/drawing.tcl` and `tools/drawing/region.tcl` of tile57.

`main.tcl` uses the drawn chart when `pack/chart.t57` is there. `ztk --headless --allow file,channels,clock,event drawn-check.tcl pack` checks the commands with no window, at the 800 by 444 points of the board.

A text has no halo yet, and between two zooms of the file some texts and depth numbers cover each other.

On a computer: `ztk --allow file,channels,env,event,clock pack/main.tcl`.
