# The chart in a ztk window

This folder is step 2 of [the plan](../PLAN.md): a live chart of the Lookout core in a window of ztk, with ztk widgets above it. It is a test program and not the app.

**On a Mac the shared texture runs in a real window** (Apple M1): `check` finds no pixel that differs from the copy, and a drag has the full 144 frames per second of the display. On Linux no window has shown it yet: `check` ran it with a software driver of Vulkan: the core drew into a texture, the Vulkan renderer of ztk drew that texture out of sight, and all pixels were those of the copy.

- On macOS, and on Linux with Wayland and Vulkan, the core draws into a texture that ztk shows, with no copy.
- On X11 ztk draws with the CPU and refuses the texture. There and on Windows the program copies the pixels of each frame.

## The answer so far

The plan holds on Linux with X11, with one condition: the core must draw into a texture that ztk shows. That was measured with the copy. A copy of the pixels works, and it is too slow for a large window.

- The chart is a widget of ztk, `lookout::chart`. The buttons and the clear label above it are normal widgets in the same scene, and they blend with the chart.
- A click on "+" zooms, a drag moves the chart, and the wheel handler is in the code but was not tested.
- The core says when a frame is due (`lookout_frame_next`). With `idle` no timer stays.
- The copy needed no change of ztk. The core got one new call for it, `lookout_render_rgba`.

## What was measured

2026-12-23, a cloud machine with 4 cores of an Intel Xeon and no GPU, Xvfb, the chart US5MD1MC at zoom 14, 1000x700 pixels. The core drew with the software Vulkan driver of Mesa (llvmpipe), so the time of the core says nothing about a real GPU. ztk draws on X11 with the CPU.

The optimized build, 300 frames, two runs:

| | Median | p95 |
|---|---|---|
| One frame | 31.1 and 31.6 ms | 34.7 and 36.8 ms |
| Of it the core | 26.8 and 27.2 ms | 29.9 and 32.1 ms |

The rest, about 4.4 ms, is the share of ztk: the copies and the draw of the window. The window reached 31 to 32 fps. A still chart used 20 ms of CPU in 10 s.

The debug build, 40 frames at each size, one run. The fill code of ztk is optimized in this build too, the rest is not:

| Window | Share of ztk, median | Core, median |
|---|---|---|
| 1000x700 | 7.7 ms | 35.6 ms |
| 1920x1080 | 19.4 ms | 54.9 ms |
| 2560x1440 | 33.7 ms | 71.9 ms |
| 3840x2160 | 65.3 ms | 121.0 ms |

The share of ztk grows with the pixels. A frame at 60 fps has 16.7 ms. The larger sizes were not measured with the optimized build.

### Windows

2026-12-23, a laptop with an Intel Iris Xe GPU and Windows 11, the same chart and view. The core drew with Direct3D 12, and ztk drew the window. The screen is 1504x983 points at 1.5, so a larger window of `LOOKOUT_SIZE` gets the size of the screen.

The optimized build, 300 frames:

| Window | Frames | One frame, median and p95 | Core, median | Share of ztk, median |
|---|---|---|---|---|
| 1350x900 px, the first size | 60.0 fps | 16.7 and 17.1 ms | 5.7 ms | 11.0 ms |
| 2256x1475 px | 38.8 fps | 25.9 and 28.5 ms | 11.9 ms | 13.4 ms |

At 1350x900 the window waits for the screen at 60 Hz, so the share of ztk includes that wait. At the size of the screen the frame is 25.9 ms, and the copy of the pixels to ztk is half of it. The debug build gave 26.7 ms at the size of the screen, and 60 fps at the first size of the window. A still chart used 0 ms of CPU in 10 s.

The picture `first-chart-windows.png` is a frame of the debug build, with the buttons and the label of ztk above the chart.

2026-12-23, a Mac with an Apple M1 and a display with 2 pixels for each point, a build with `-Doptimize=fast`, the same chart and view, 300 frames of a drag:

| | Shared texture, 2000x1400 px | Copy | Shared texture, 2880x1800 px | Copy |
|---|---|---|---|---|
| Frames per second | 144.9 | 82.7 | 144.6 | 50.7 |
| The core, median | 1.5 ms | 7.1 ms | 2.4 ms | 11.8 ms |
| One frame, median and p95 | 6.9 and 7.3 ms | 12.0 and 12.9 ms | 6.9 and 8.0 ms | 19.4 and 20.7 ms |

Not tested: Wayland and a phone. Windows reaches 60 fps only in a small window.

## The chart on the canvas of ztk

`surface.zig` draws the same chart with items of the canvas of ztk and without the renderer of the core. `tile57_chart_surface` gives each area, line, sign, and text one time, and each becomes a `path` item. Then only the view moves. Both renderers start at the same place with the same settings:

```sh
export LOOKOUT_VIEW=-76.4767,38.9763,14
lookout-chart CHART.pmtiles -renderer core bench 200 core.png
lookout-chart CHART.pmtiles -renderer canvas bench 200 canvas.png
```

The first form draws the whole chart, and it is slow. In `canvas-and-core.png` the core is on the left and the canvas on the right.

US5MD1MC at zoom 14 is 717 areas, 2,674 lines, 4,316 signs, and 130 texts: 7,837 items or a few more, because the halo of a text is an item of its own. They have 397,050 points. Another 6,494 calls are below their scale limit at this zoom and make no item.

2026-12-23, the cloud machine of the first table, 1000x700 pixels, X11, the CPU renderer of ztk, a build with `-Doptimize=safe`, 200 frames of a drag, one run each:

| | Canvas | Core |
|---|---|---|
| Load | 359 ms | not measured |
| First frame | 1,068 ms | not measured |
| One frame of a drag, median and p95 | 92.6 and 103.4 ms | 57.8 and 67.4 ms |

The core drew with a software Vulkan driver, so neither column says how a real GPU does. With no display (`ZTK_HEADLESS=1`) the canvas needed 133 to 137 ms for one frame.

The canvas does not do these things yet:

- Signs, texts, and line widths grow with the zoom. The core keeps their size.
- An area with a pattern has a clear color.
- A text is an outline and no string, and its place is not the one of the core.
- A scale limit holds for the first zoom only. Another zoom loads no items.
- The base map around the chart is missing.

## Why a texture and not a surface

- ztk speaks the Wayland protocol itself, without libwayland. Vulkan needs the `wl_display` of libwayland, so the core cannot get a `wl_surface` of ztk.
- A child window on X11 or Windows covers the widgets of ztk below it, and a clear widget above it needs a window of its own.
- ztk gives each external image a texture of its own (`src/text/external.zig` of ztk), so a texture of the core has a place in the scene.

## How the texture is shared

- `lookout_render_texture` of the core draws a frame into a texture of `lookout_texture_create`, and returns when the GPU has drawn it. `lookout_texture_get_handle` gives the `id<MTLTexture>`, or the memory of the Vulkan image.
- `Externals.show` of ztk shows such a texture in a widget. It is on the branch `feature/external-image-from-a-program-texture-2` of ztk, and `build.zig.zon` names its commit.
- `shared.zig` has a ring of three textures. The core gets a texture only after ztk has given it back, so it never draws into the one on the screen.
- When the core gives no texture, or ztk refuses it (`Texture.refused`), the program copies the pixels.

`LOOKOUT_COPY=1` turns the sharing off, to compare the two.

## The next step

1. Linux: run both on Wayland with a real GPU.
2. Windows: a shared Direct3D 12 texture. ztk keeps external images in buffers there today.
3. The core on a thread of its own.

## Two things to decide or fix

- The core builds with Zig 0.16 and ztk with Zig 0.17, so this folder has a build of its own and links the core as a C library. The core needs a move to 0.17.
- The optimized build takes about 10 minutes on this machine. The debug build takes 42 seconds.

## Run it

```sh
zig build lib -Doptimize=ReleaseFast     # Zig 0.16, in the root of the repository
cd ztk/chart && zig build -Doptimize=debug   # Zig 0.17
zig-out/bin/lookout-chart bake US5MD1MC.000 US5MD1MC.pmtiles
LOOKOUT_VIEW=-76.4767,38.9763,14 zig-out/bin/lookout-chart US5MD1MC.pmtiles
LOOKOUT_VIEW=-76.4767,38.9763,14 zig-out/bin/lookout-chart US5MD1MC.pmtiles check
LOOKOUT_SIZE=1920x1080 zig-out/bin/lookout-chart US5MD1MC.pmtiles bench 300 shot.png
```

`check` compares the shared texture with the copy and prints how many pixels differ. It needs no display. The bench says in its first line if it shares a texture or copies. Run it a second time with `LOOKOUT_COPY=1` in front to get the numbers of the copy. With shared textures `shot.png` has no chart in it: the snapshot of ztk draws on the CPU, and skips a texture of the program. `-Doptimize=fast` makes the optimized build of this folder.

On Windows, build the core for windows-gnu, because ztk builds for no other ABI, and take the compiler_rt of Zig 0.16 out of libtile57.a, because the one of Zig 0.17 has the same symbols:

```sh
zig build lib -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseFast   # Zig 0.16
zig ar d zig-out/lib/libtile57.a compiler_rt.obj                   # Zig 0.17
cd ztk/chart && zig build -Dtarget=x86_64-windows-gnu
```

`main.zig` then gives the core `roundq`, which the std of Zig 0.16 calls and the compiler_rt of Zig 0.17 has no more. A debug build for Windows uses LLVM, because the backend of Zig builds no inline assembly of ztcl there.

For a Raspberry Pi, `scripts/package-raspberry-pi.sh` builds everything on another machine and makes one file:

```sh
ZIG16=... ZIG17=... sh scripts/package-raspberry-pi.sh 0.0.1 US5MD1MC.pmtiles
```

On the Pi, in a terminal of its desktop:

```sh
tar -xf LookoutChart-0.0.1-raspberry-pi.tar.xz
cd LookoutChart-0.0.1-raspberry-pi
sh bench.sh
```

`sh start.sh` starts the chart. On Wayland it sets `ZTK_RENDERER=cpu` for the graphics chip of the Pi (driver v3d), because ztk loses the picture of the chart there when it draws the window with the chip. X11 needs no setting.

`bench.sh` runs the shared texture, the copy, and the canvas at three sizes and writes `report.txt`. The first run on a real Pi was on 2026-12-23: a Raspberry Pi 5 with 4 GB, Debian 13, Mesa 26.2.8, and its touch screen of 720x1280. The median of one frame while the chart moves, with a picture of the screen for each row:

| Window | 720x700 | 720x1280 |
|---|---|---|
| Wayland (Weston 14), `start.sh` | 14.4 ms | 22.4 ms |
| X11 (Xorg 21.1, Openbox) | 15.9 ms | not measured |

macOS needs no other library: the core has libpng and libwebp in it. `US5MD1MC.000` is in the repository tile57-testsuite, and in `bindings/go/testdata` of tile57. The bench needs a display: the headless backend draws no window.

The folder of a Windows release, with the plugin host and the plugins:

```sh
bash scripts/build-wamr.sh windows-x64-gnu
zig build lib -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseFast -Dplugins=true   # Zig 0.16
zig build plugins -Doptimize=ReleaseFast                                         # Zig 0.16
zig ar d zig-out/lib/libtile57.a compiler_rt.obj                                 # Zig 0.17
cd ztk/chart && zig build package -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseFast -Dplugins=true -Dversion=VERSION -Dplugin-dir=../../zig-out/plugins-bundled
```

`scripts/package-windows.sh VERSION` runs these steps and zips the folder as `LookoutMarine-VERSION-windows-x64.zip`, the name of the Windows zip of a release. The job windows of `release.yml` runs it. The steps write `zig-out/package/LookoutMarine/`: `LookoutMarine.exe`, made by `ztk bundle` of the pinned ztk with the icon, the name, and the version, and `plugins/`. The program asks `ztk.appbin.own` for its payload, so it has the app slot that `ztk bundle --runner` needs. macOS needs its frameworks in place of Vulkan. `US5MD1MC.000` is in the repository tile57-testsuite. The bench needs a display: the headless backend draws no window.
