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
| 10. The old code goes | `apple/`, `linux/`, `android/`, and `windows/` are deleted | Winifred |

Steps 1 to 4 start at once. Step 2 decides if the plan holds, so its first result comes before step 5.

## The canvas of ztk

The chart itself comes from the core, on the graphics card. Jeremy asked if the canvas of ztk can draw it. This is the way there:

1. **What moves on the chart is drawn by the canvas of ztk:** own ship, vessels with name and course, routes, markers, the ruler, and the sign of an alarm. It is a real test of the canvas on each system.
2. **The whole chart on the canvas is an experiment behind a switch,** and is measured against the core: the time of a frame while the chart moves, turns, and zooms, and the memory. What is too slow is repaired in ztk. The core stays the main way until the numbers say something else.

## Decisions that are open

- **The surface of the chart.** The core draws with Metal, Direct3D 12, or Vulkan on a surface that it gets. ztk must give it one, and draw its own widgets above it. Or the core draws into a texture that ztk shows. Step 2 measures both.
- **X11.** The core draws only on Wayland today.
- **The branches `feat/remarkable-shell` and `feat/visionpro`** are not in a release. They stay as they are, and this plan does not include them.

What people see changes in public only when Jeremy has seen the pictures: the README, the site, and the store texts.
