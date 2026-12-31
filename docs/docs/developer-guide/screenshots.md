---
id: screenshots
title: Pictures of the app
sidebar_position: 4
---

# Pictures of the app

A picture shows a fault that a test does not see: a soft letter, a button on another
button, a chart that did not draw. Take one after each change of a screen, and look at
it before you send the change.

## Taking the pictures of the guide

`sh ztk/design/guide.sh HOME FOLDER` takes them on Linux, with a boat and ships that are
made up. They show the Golden Gate, and the night at anchor shows Annapolis. The top of
the file has the details. Each picture is the whole window, in one
of two sizes: `desktop` for every page, and `phone` for small screens. Do not cut a picture,
and do not mix the two sizes in one section.

## Taking a picture on Linux

You need `xvfb` and ImageMagick. No window opens on your desktop, and your own settings
stay as they are.

1. Go to `ztk/`, and name a chart and an empty home:

   ```sh
   chart=$(find ../zig-pkg -name US5MD1MC.000 | head -1)
   home=$(mktemp -d)
   ```

2. Start a screen of the size of the window, and the app in it:

   ```sh
   Xvfb :90 -screen 0 1280x800x24 &
   env -u WAYLAND_DISPLAY DISPLAY=:90 HOME=$home zig-out/bin/lookout app/main.tcl $chart &
   ```

3. Wait until the chart is there. The first start makes the cell into a chart. Then take
   the picture:

   ```sh
   DISPLAY=:90 import -window root lookout.png
   ```

4. Stop both programs:

   ```sh
   kill %2 %1
   ```

## Taking a picture on a Mac

Press **Shift+Command+4**, then the space bar, and click the window. Hold **Option** while
you click to leave out the shadow.

## Examining a picture

Look at these in this order:

1. **Is the whole window there?** Something cut off at an edge is a fault of the layout.
2. **Is the chart there?** A flat color shows that the view is away from the data. It does
   not show that the chart failed.
3. **Are the letters and symbols sharp at 100%?** Soft ones show that something changed
   the size of the picture after the core drew it.
4. **Does a control cover another one, or a word on the chart?**
5. **Is each of the three schemes right?** Look at day, dusk, and night. Nothing may be
   bright at night.
6. **Is it right on a phone?** Make the window as narrow as it goes.

## Saving a picture for these pages

The pictures of the docs are WebP with quality 88, in `docs/docs/img/`. A chart as a PNG
is about four times as large.

```sh
convert lookout.png -quality 88 docs/docs/img/NAME.webp
```

**Show no real ships.** A real AIS signal has the name and the place of somebody. Take the
made-up ships of the demo in place of them.
