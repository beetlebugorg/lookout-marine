# Lookout Marine with one interface, made with ztk

The six interfaces in `apple/`, `linux/`, `android/`, and `windows/` go. One app, made with ztk, takes their place on macOS, iPadOS, iOS, Linux, Windows, and Android. Asked for by Jeremy on 2026-12-23. The work is on the branch `feature/ztk`.

## What stays

- The core in `src/`: charts, camera, settings, pick reports, plugins, and downloads. The app calls it through `include/`.
- The plugins, the plugin SDK, and the settings files of the people who use Lookout today.
- The rules of [AGENTS.md](../AGENTS.md): SI units at each boundary, colors as tokens, and no work when nothing changes.

## What must be true before the old code goes

1. Each feature of the old apps is in the list `ztk/features.md`, and works in the new app on each system that had it.
2. The chart moves at 60 fps on each system, measured, and an idle chart uses no CPU.
3. The app opens the charts, the settings, and the plugins of an old installation.
4. The app installs from the same kinds of files as today.

An old interface is deleted on this branch when its system has all four.

## The first goal: a preview that one real person can try

Jeremy, 2026-12-23: "lets get a preview build going". mgrouch, who builds a Raspberry Pi system for boats, asked for the cross in the middle in October (#101) and gets this build first.

**It can do this, and nothing more:**

| | |
|---|---|
| Chart | open a cell or a prepared chart, drag, turn, zoom, by touch, trackpad, and mouse |
| Cross | on a touch screen while the chart is moved, with its position and the distance from the boat |
| Report | a tap opens what is at the place, a mouse click opens it from the menu |
| Boat | position, course, and speed from Signal K or NMEA 0183, and "Back to boat" |
| Look | day and night, from the design of Faye |
| Not in it | downloads from NOAA, plugins to install, routes, all other settings. A button for something that is missing is not there |

**The systems, in this order:** Linux on a Raspberry Pi 4 and 5 (arm64), Linux on a PC (x86_64), Windows. macOS after them, because an app without a signature needs extra steps there.

**The form:** one file to download for each system, unpack, start. No installation, no build, no terminal. The first screen says "Early build. Not for navigation.", and the version has the commit.

**Before it goes to anybody:**
1. One of us, who did not build it, downloads it from the page as a stranger, on that system, and uses it for ten minutes with a chart and a moving boat.
2. It runs for an hour, and an idle chart uses no CPU.
3. It keeps apart from an old installation: its own folder for settings.
4. What was not tried stands in the first lines of the text beside the download.
5. Jeremy says yes to the release.

The chart comes from the core as a copied or shared picture. The canvas takes its place when it is as good, so the preview does not wait for it.

## The steps

| Step | Result | Who leads |
|---|---|---|
| 1. The list of features | `ztk/features.md`: each feature, each system, where the old code is, and how to test it | Reed |
| 2. The chart in a ztk window | A window of ztk with a live chart of the core, on macOS, Linux, and Windows, with buttons of ztk on top of it, and the measured speed | Max |
| 3. The structure | `ztk/README.md`: the commands `lookout::`, the threads, the events, and the folders | Drew |
| 4. The design | Pictures of each screen for a phone, a tablet, and a computer, by day and at night | Faye |
| 5. The app on a computer | Chart, settings, chart library, pick report, and plugins | Faye, Drew |
| 6. The app on a phone and a tablet | Touch, the safe areas, and the life of an app in the background | Cole |
| 7. Builds and packages | One command for each system, and the checks on GitHub | Grace |
| 8. Tests | A test drives the app with no screen, for each line of the list | Tess |
| 9. Attacks | Lost surfaces, bad plugins, bad charts, sockets, and memory over a day | Paige |
| 10. The old code goes | `apple/`, `linux/`, and `windows/` are deleted. `android/` goes when the new app runs there | Winifred |

Steps 1 to 4 start at once. Step 2 decides if the plan holds, so its first result comes before step 5.

## The whole chart on the canvas of ztk

Jeremy, 2026-12-23: test a full canvas implementation, use it to drive the speed of the canvas, and "then charttable is just a secondary map type". So this is the goal:

| Map | Drawn by |
|---|---|
| The nautical chart: S-57 and S-101 cells, with the rules of tile57 | the canvas of ztk |
| A map with a style of its own: MapLibre styles by link, such as Seascape | charttable, as a picture in a texture |
| Satellite pictures and raster charts (MBTiles, BSB/KAP) | open: tiles are pictures, so the canvas can show them too |
| What moves: own ship, vessels, routes, markers, the ruler, alarms | the canvas of ztk, above each map |

**Why it can be more than a test.** With the chart on the canvas there is one renderer and one scene. The core needs no surface, no shared texture, and no second GPU device, and buttons, boats, and the chart are drawn together. The canvas gets a real and hard task: a harbor chart has thousands of areas, lines, signs, and texts that turn and zoom.

**How:** `lookout::view -renderer core|canvas`. Both show the same chart at the same place, so that a picture and a number can be compared at any time. tile57 gives the areas, lines, signs, and texts with their order, colors, and scale limits. The canvas draws them. The rules of the chart stay in tile57.

**What is measured,** in an optimized build, with the chart US5MD1MC and with a library of 139 charts, at 1000x700, 1920x1080, and 3840x2160, on macOS, Windows, Linux, and a phone:

| | Aim |
|---|---|
| Drag, turn, and zoom | 16.7 ms for a frame, also for the slowest 1 % |
| The first picture of a chart | not slower than the core |
| Change of day and night, or of a depth setting | under 100 ms |
| Memory | not more than two times the core |
| A chart that nobody touches | no frame, no CPU |

**The way:** first all of it, also when it is slow. Then the slowest thing, one after the other, each as a change of ztk with a test and a number before and after. A repair goes into the canvas of ztk, never into a special path only for Lookout.

**Until the numbers are there,** the chart also runs through charttable, as today. `-renderer core` shows it. So the app is never without a chart, and each step of the canvas has something to be compared with. The canvas takes over on a system when its numbers and its pictures are as good there, and Jeremy sees both pictures first.

## Decisions that are open

- **The surface of the chart.** The core draws with Metal, Direct3D 12, or Vulkan on a surface that it gets. ztk must give it one, and draw its own widgets above it. Or the core draws into a texture that ztk shows. Step 2 measures both.
- **X11.** The core draws only on Wayland today.
- **The branches `feat/remarkable-shell` and `feat/visionpro`** are not in a release. They stay as they are, and this plan does not include them.

What people see changes in public only when Jeremy has seen the pictures: the README, the site, and the store texts.
