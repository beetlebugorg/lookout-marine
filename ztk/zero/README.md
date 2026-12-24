# Lookout with prepared charts, for a board with no operating system

The screens of the app (`../app`) on ztk alone, with no core. `cards.tcl` shows tiles that tile57 drew before, and gives `lookout::view` and `lookout::chart`. For all other commands the stand-in of the tests (`../test/core.tcl`) says that nothing is connected.

**It is a first try, and not for navigation:** there is no report of an object, no safety depth of one's own, and no position.

1. Draw the charts: build `dump.c` with the header and the library of tile57, then run `exact.py FOLDER`. FOLDER holds `bk-base17`, the charts of NOAA after `tile57 bake`. The tiles go to `pack/charts`, with the exact colors.
2. Put `main.tcl`, `cards.tcl`, `../test/core.tcl`, and the folder `../app` into `pack`.
3. `ztk --headless --allow file,channels,exec,clock,event tools/pi-app.tcl pack lookout.zip clock,event,channels,file` in ztk writes the app.
4. `zig build pi -Dpi-fast=true -Dpi-app=lookout.zip` in ztk builds the image. The board takes an image of at most 48 MB over Wi-Fi.

On a computer: `ztk --allow file,channels,env,event,clock pack/main.tcl`.
