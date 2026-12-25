---
id: architecture
title: Architecture
sidebar_position: 1
---

# Architecture

Lookout is one app for all systems. It has two parts. The **core** draws the chart
and knows every rule about charts, depths, and alarms. The **app** has the window,
the buttons, and the words.

```
 ztk/app/*.tcl       the screens: layout, words, gestures        Tcl
      |   lookout::chart zoom 1        ^  <<LookoutView>>
      v                                |
 ztk/src/*.zig       the commands of the screens, the threads     Zig
      |   include/lookout*.h           ^
      v                                |
 src/*.zig           the core: camera, library, alarms, plugins   Zig
      |                                ^
      v                                |
 charttable          draws the chart with the GPU
 tile57              reads the cells, and makes them into charts
```

| Part | What it does | Where |
|---|---|---|
| The screens | Each panel, button, and word that you see | `ztk/app/` |
| The commands | Give the screens the core, with no pointer and no thread | `ztk/src/` |
| The core | The library of charts, the mariner settings, the alarms, the plugin host | `src/` |
| The C headers | All that the app may call in the core | `include/` |
| The plugins | AIS, NMEA 0183, Signal K, own ship, laylines | `plugins/` |

Lookout stands on four other projects. `build.zig.zon` and `ztk/build.zig.zon` name
the exact commit of each one, and Zig gets them for you.

| Project | What Lookout takes from it |
|---|---|
| [tile57](https://github.com/beetlebugorg/tile57) | S-57 and S-101 cells, the S-101 portrayal, the archives of prepared charts |
| [charttable](https://github.com/beetlebugorg/charttable) | The drawing of the chart with Metal, Vulkan, or Direct3D 12 |
| [ztk](https://github.com/beetlebugorg/ztk) | The window and the widgets, on every system |
| [ztcl](https://github.com/beetlebugorg/ztcl) | The Tcl language, and the WebAssembly engine that runs the plugins |

## Why the core has no user interface

**The core decides, and the app shows.** A rule about safety is in the core, with a
test, one time. A screen can not change it by mistake.

The app reaches the core only through the headers in `include/`. So you can build
another program on the core: `src/main.zig` is one, and it has no window.

## Why the screens are in Tcl

A screen is text, not a compiled program. You change a file in `ztk/app/`, start the
app again, and see it, with no build. Refer to [Changing the app](changing-the-app.md).

## How a drag reaches the chart {#threads}

The app has two threads that matter here.

| Thread | What it does | What it never does |
|---|---|---|
| Main | The window, the widgets, the scripts, your hand | Wait for the chart, a slow job on a disk, or the network |
| Chart | Owns the chart, moves it, and draws each frame | Touch a widget or a script |

A drag goes this way:

1. The main thread gets the movement of your hand and runs `lookout::chart pan`.
2. That command puts a job in a queue and returns at once.
3. The chart thread takes the job. Movements that wait are added up into one, so a
   slow frame never leaves a queue of old ones.
4. The chart thread draws the frame and copies one small record: the view, the scale,
   and the place of your boat.
5. The main thread gets the event `<<LookoutView>>`. The screens read the record and
   set their numbers.

When nothing moves, both threads sleep. No timer runs.

## How a frame gets onto the screen

The core draws out of sight. Two ways lead to the window, and the app takes the first
one that works:

1. **A shared texture.** The window shows the texture of the core, with no copy. The
   Mac, the iPhone, and Linux with Wayland have this way.
2. **A copy of the pixels.** X11 and Windows have this way. So has a GPU that can not
   share a texture. `LOOKOUT_COPY=1` forces it, to compare the two.

## How the commands are made

A command of the core for the screens is `lookout::AREA VERB`, such as
`lookout::chart zoom 1`. There are three kinds.

| Kind | What it does | Example |
|---|---|---|
| State | Returns at once, from the record of the last frame | `lookout::chart scale` |
| Action | Returns at once, and the chart does it soon | `lookout::chart zoom 1` |
| Question | Calls your `-command` one time with the answer | `lookout::chart water -command CMD` |

An event has no data. It says "this changed, read it again". A screen that missed one
event is right again after the next one.

`ztk/README.md` in the repository lists each command, each event, and the function of
the core behind it.

## Where the code lives

```
include/          the C headers of the core
src/              the core
  root.zig          the chart handle: the views, the boat, the alarms
  ct/               the way to charttable
  capi/             the functions of the headers
  plugin/           the plugin host and its permissions
  shell/            what each screen needs: formats, depths, colors
plugins/          the plugins that come with Lookout
ztk/              the app
  app/              the screens
  src/              the commands and the threads
  test/             the tests of the screens, and scripts for the real core
scripts/          the packages for each system
docs/             these pages
android/          the app for Android, until the new app runs there
apple/ linux/ windows/   the apps before this one
```

The folders `apple/`, `linux/`, and `windows/` have the apps of version 0.3 and
older. They get no new work and will go.
