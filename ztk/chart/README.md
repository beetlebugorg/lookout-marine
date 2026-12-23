# The chart in a ztk window

This folder is step 2 of [the plan](../PLAN.md): a live chart of the Lookout core in a window of ztk, with ztk widgets above it. It is a test program and not the app. It is half done: it copies the pixels of each frame, and the step after it shares a texture.

## The answer so far

The plan holds on Linux with X11, with one condition: the core must draw into a texture that ztk shows. A copy of the pixels works, and it is too slow for a large window.

- The chart is a widget of ztk, `lookout::chart`. The buttons and the clear label above it are normal widgets in the same scene, and they blend with the chart.
- A click on "+" zooms, a drag moves the chart, and the wheel handler is in the code but was not tested.
- The core says when a frame is due (`lookout_frame_next`). With `idle` no timer stays.
- ztk needed no change for this. The core got one new call, `lookout_render_rgba`.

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

Not tested: a real GPU, Wayland, macOS, Windows, and a phone. The 60 fps of the plan are not shown on any system.

## Why a texture and not a surface

- ztk speaks the Wayland protocol itself, without libwayland. Vulkan needs the `wl_display` of libwayland, so the core cannot get a `wl_surface` of ztk.
- A child window on X11 or Windows covers the widgets of ztk below it, and a clear widget above it needs a window of its own.
- ztk gives each external image a texture of its own (`src/text/external.zig` of ztk), so a texture of the core has a place in the scene.

## The next step

1. ztk: an external image that is a texture of the program and not bytes, in `external.zig` and the three GPU renderers.
2. macOS: `Gpu.renderTexture` of charttable already draws into a texture of the host. ztk and charttable both take the default device of Metal, so the texture needs no copy. This is the shortest way to a number on a real GPU.
3. Linux: charttable exports its image as a dma-buf, and ztk imports it. `createExported` in `vulkan.zig` of ztk is the same work in the other direction.
4. Windows: a shared Direct3D 12 texture. ztk keeps external images in buffers there today.
5. A ring of two or three textures, so the core never draws into the one that ztk shows, and the core on a thread of its own.

## Two things to decide or fix

- The core builds with Zig 0.16 and ztk with Zig 0.17, so this folder has a build of its own and links the core as a C library. The core needs a move to 0.17.
- The optimized build takes about 10 minutes on this machine. The debug build takes 42 seconds.

## Run it

```sh
zig build lib -Doptimize=ReleaseFast     # Zig 0.16, in the root of the repository
cd ztk/chart && zig build -Doptimize=debug   # Zig 0.17
zig-out/bin/lookout-chart bake US5MD1MC.000 US5MD1MC.pmtiles
LOOKOUT_VIEW=-76.4767,38.9763,14 zig-out/bin/lookout-chart US5MD1MC.pmtiles
LOOKOUT_SIZE=1920x1080 zig-out/bin/lookout-chart US5MD1MC.pmtiles bench 300 shot.png
```

`build.zig` links the libraries of Linux. macOS needs its frameworks in place of Vulkan. `US5MD1MC.000` is in the repository tile57-testsuite. The bench needs a display: the headless backend draws no window.
