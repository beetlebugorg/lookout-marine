---
id: changing-the-app
title: Changing the app
sidebar_position: 3
---

# Changing the app

The screens of Lookout are Tcl files in `ztk/app/`. You change one, start the app, and
see it. You need the program one time: [build Lookout](building.md) first.

## Changing a word and seeing it

1. Go to `ztk/` and start the app from the source files:

   ```sh
   LOOKOUT_MULTI=1 zig-out/bin/lookout app/main.tcl
   ```

   With `app/main.tcl` the program takes the screens from the source, not from its own
   copy. `LOOKOUT_MULTI=1` lets it run beside a Lookout that is open.

2. Open `app/commands.tcl` and find this line:

   ```tcl
   commands::define fit "Show all charts" 0 {::lookout::chart fit} chart
   ```

3. Change the words, save the file, and start the app again. Press the button
   with the pin at the top: your words are there.

The app keeps its settings in your home folder. To leave them alone while you try
things, give it an empty folder:

```sh
export XDG_CONFIG_HOME=$(mktemp -d) XDG_DATA_HOME=$(mktemp -d)
```

## Adding a command to the menu

A command is one line in `app/commands.tcl`. It gives the words, the key, and what to do:

```tcl
commands::define close-in "Zoom in two steps" Shift+Z {::lookout::chart zoom 2} chart
```

The last word `chart` means that the command needs an open chart. The menu and the keys
read the same table.

## Showing a number from the chart

A screen reads the state, and reads it again when the event comes. This label shows the
scale:

```tcl
label .myscale
pack .myscale
proc Scale {} { .myscale configure -text "1:[format %.0f [::lookout::chart scale]]" }
app::on .myscale <<LookoutView>> Scale
Scale
```

`app::on` ends with the widget, so a closed screen gets no events.

## Finding the file of a screen

| What you see | File |
|---|---|
| The numbers of the boat, the scale, the buttons on the chart | `app/hud/` |
| The report of a place | `app/pick/` |
| The settings | `app/settings/` and `app/page.tcl` |
| The charts, and the ones from NOAA | `app/library/` and `app/noaa/` |
| The alarms | `app/alarm/` |
| Colors, sizes, and spaces | `app/theme.css` |
| The gestures on the chart | `app/chart/gestures.tcl` |

**Colors are only in `theme.css`.** Each color there has a value for day, dusk, and
night. A color in another file stays bright at night.

## Testing a screen

A test uses the app as a person does, and needs no display. It finds a control by the
words that a person reads:

```tcl
test chart.zoom-1 {the button zooms in} -setup { screen_on phone } -body {
    drive::click "Zoom in"
    core::calls {chart zoom *}
} -result {{chart zoom 1}}
```

```sh
~/ztk/bin/ztk test test/app/screen.test
```

The core is a stand-in in these tests. `core::calls` gives what the screen asked of it.
The test refuses a click on a control that is hidden, covered, or outside the window.

Make your test fail one time before you trust it.

## Building the program again at each save

The Tcl files need no build: start the app again, and it reads them. The Zig files in
`ztk/src/` are the program itself. On x86_64 Linux one command builds it again at each
save, in about a second:

```sh
sh scripts/loop.sh
```

It builds the core one time, in a few minutes, and then waits in `ztk/`. Save a file in
`ztk/src/`, and `zig-out/bin/lookout` is new after about a second. Start the app again,
as in the steps above. A fault in your change shows in the window of the loop. Press
**Ctrl+C** to stop it.

- The program of the loop is a Debug build, made by Zig itself and with no LLVM. Zig 0.17
  can do that only on x86_64 Linux, so on other systems the script stops and says so.
- The core comes without WebP, so online elevation tiles in WebP do not draw. Run
  `zig build lib plugins` afterwards for the core with WebP.
- It can run all day. In an hour of 30 edits, each took 0.7 to 1.1 seconds, and the
  compiler held 1.3 GB at the start and at the end. Have 2 GB of memory free for it.

## Adding a function of the core

Do this when a screen needs something that no command gives.

1. Write the function in `src/` with a test. Give it a declaration in `include/` and an
   export in `src/capi/`.
2. Add it to `ztk/src/c.zig`: the declaration, and the field in `Api` and in `core`.
3. Add a verb to the file of its area in `ztk/src/areas/`. An action or a question is a
   job for the chart thread. Refer to [the threads](architecture.md#how-a-drag-reaches-the-chart).
4. Test the verb in `ztk/src/chart_test.zig` with a stand-in, and in `ztk/test/core/`
   with the real core.

## Watching what the app does

| Variable | What it does |
|---|---|
| `LOOKOUT_NMEA=HOST:PORT` | Gives the boat a source of NMEA 0183 over TCP |
| `LOOKOUT_MULTI=1` | Opens one more window beside a Lookout that is open |
| `LOOKOUT_COPY=1` | Shows the chart with a copy of its pixels |
| `LOOKOUT_TIMING=1` | Prints how long each part of a frame took |
| `ZTK_HEADLESS=1` | Runs with no display |

## Sending your change

Open a pull request on [GitHub](https://github.com/beetlebugorg/lookout-marine). Write
what a person sees that was not so before, and what you tried it on. Never put data of
real ships into a test or a picture: it has the names and the places of other people.
