# Plan: Lookout Marine on ztk

Status: plan and first stage. The work stays on its branch until the owner approves the port.

## The goal

ztk is the kernel of Lookout Marine. The ztk App and its ztcl interpreter own the event loop, the windows, the input, the settings, the timers, the sockets, and the plugins. Everything else is a part that ztk loads:

| Part | What it is in ztk |
|---|---|
| the chart | A ztcl package of native commands, `lookout::*`, over the C API of the core (`include/lookout.h`). |
| the chrome | Tcl and Tk with a CSS stylesheet, in `ztk/app/`. |
| a plugin | A wasm module that `ztcl::wasm` runs. Its host calls are Tcl commands. |
| a data source | A Tcl channel: a socket of NMEA 0183, a WebSocket of Signal K, or a file of a replay. |
| a setting | A Tcl variable, saved by ztk. |
| an alarm | A Tcl event that the chrome shows and ztk sounds. |

One app runs on each platform that ztk has: Linux, macOS, Windows, iOS, Android, and the web. The four native shells stay until the ztk app has each of their features (the section "Parity").

## Why ztk is the kernel

- The core today has a second kernel of its own: the plugin host of `src/plugin/` has a broker, a queue, budgets, sockets, HTTP, WebSocket, storage, and a watchdog, on WAMR. ztcl has each of these: the event loop, channels, `ztcl::wasm`, the compute limit, the memory limit, the capabilities, and safe child interpreters.
- `ztcl::wasm` links each import of a module to a Tcl command prefix, and counts the compute units and the memory of the module. So a plugin gets its limits and its grants from ztcl, and the WAMR archive of each target goes away (`scripts/build-wamr.sh`, cmake).
- Each shell writes the same chrome again in Swift, Kotlin, GTK, and C++. One Tcl chrome replaces four.
- An idle boat is an idle event loop. ztk wakes only for an event, a timer, or a frame request (AGENTS.md: Idle means idle).

## The layers

| Layer | Path | Language | Contents |
|---|---|---|---|
| core | `src/` | Zig | The chart, the camera, the bake, and the C API. The plugin host leaves it (stage 3). |
| bridge | `ztk/src/` | Zig | The package `lookout`: the commands `lookout::*`. Each command calls the C API. It has no UI and no loop. |
| plugins | `ztk/lib/plugins/` | Tcl | The plugin host on `ztcl::wasm`: load, grants, imports, limits, restart. |
| chrome | `ztk/app/` | Tcl, CSS | The window, the chart, the readouts, the panels, and the settings. |
| program | `ztk/src/main.zig` | Zig | Starts ztk with the package. Stage 4 makes it a `ztk bundle` of the scripts with a runtime that has the package. |

## The chart in a ztk window

The core draws the chart with Metal or Vulkan. ztk has no widget that shows the surface of another renderer (request R1 in [ztk-requests.md](ztk-requests.md)).

1. Stage 1, the snapshot path. The core opens with no window. `lookout::frame PHOTO` renders a frame offscreen, reads it with `lookout_snapshot_rgba`, and puts it into a Tk photo. The chrome renders only when `lookout::dirty` is 1.
2. Stage 2, the surface path. With R1, the chart widget gives the native handle of its surface, and the core draws into it with `lookout_open_in_window`. The snapshot path stays for the headless backend and the tests.

## The chart draws through ztk

The end state has no GPU code in Lookout and no charttable. tile57 draws the chart through ztk, as one more backend of its render engine:

- tile57 has two seams for a backend. `src/render/canvas.zig` is the primitive canvas: resolved colours and flat geometry in pixel space, with the raster, PDF, and C callback canvases as its implementations. `src/render/vector.zig` (VectorSurface) gives the same portrayal as a world-space stream, so a host moves the view with a transform and does not portray again for a pan or a zoom.
- A ztk backend of tile57 takes the VectorSurface stream into the drawing API of ztk as meshes that stay on the GPU, and draws them with the view transform of each frame. The canvas seam gives the same chart in pixel space for the headless backend, the tests, and a print.
- ztk draws with its renderer on each platform: Vulkan, Metal, Direct3D 12, WebGPU, WebGL 2, or the CPU.

This removes charttable from Lookout (its style, tile sources, tessellators, and the Metal, Vulkan, and Direct3D 12 backends), the surface code of each shell (`lookout_open_in_window`, `lookout_attach_surface`), and the snapshot path. The web build of the chart comes from the web build of ztk.

The drawing API of ztk is a plan (`docs/dev/drawing-api.md` of ztk). The backend needs these parts of it (ztk request R14):

- Meshes that stay on the GPU between frames, with a transform of the view for each frame, so a pan uploads no vertices.
- Fills with a pattern of an atlas, lines with a dash pattern, symbols and text at a constant screen size at a world point, and SDF glyphs.
- One draw order for many thousands of items, in the order of the stream.
- A layer for a widget that draws only these items, clipped to the widget, under the chrome.

Stage 1 and stage 2 are steps to this end. Stage 5 adds the ztk backend to tile57 and removes charttable.

## The plugins on `ztcl::wasm`

A plugin today is a wasm module for WAMR with the imports of `plugins/common/lk2.zig` (the SDK). The host side moves to Tcl:

- `lookout::plugin load MANIFEST` reads the manifest, checks the grants, and makes a safe child interpreter for the plugin with `ztk::limit -compute N -memory M`.
- In the child, `ztcl::wasm instantiate` links each import of the SDK to a Tcl command of the host: the inputs, the stores, the tables, the overlay, the alarms, the sockets. A grant is a command that the child has. A plugin with no grant for a socket has no socket command.
- The update heartbeat of a plugin is an `after` of ztk. It stops when each input of the plugin is stale and the plugin has been told one time.
- The overlay commands of a plugin go to the core through `lookout::overlay`, the same retained scene as today (`src/overlay.zig`).

The SDK (`plugins/common/`) keeps its API, so the shipped plugins build with no change. The gate of AGENTS.md (one CPA alarm, `live, 0 denied call(s)`) runs on the new host before WAMR goes.

## The commands of `lookout::`

| Command | C API |
|---|---|
| `lookout::open WIDTH HEIGHT PATH ?PATH ...?` | `lookout_open_charts` |
| `lookout::close` | `lookout_close` |
| `lookout::resize W H` | `lookout_resize` |
| `lookout::view ?LON LAT ZOOM ROTATION?` | `lookout_get_view`, `lookout_set_view` |
| `lookout::fit` | `lookout_fit_chart` |
| `lookout::pan DX DY` | `lookout_pan_logical` |
| `lookout::zoom DZOOM X Y` | `lookout_zoom_at_logical` |
| `lookout::geo X Y` | `lookout_screen_to_geo` |
| `lookout::scale` | `lookout_scale_denominator` |
| `lookout::scheme` | `lookout_cycle_scheme` |
| `lookout::toggle text\|soundings\|other` | `lookout_toggle_*` |
| `lookout::dirty` | `lookout_needs_redraw`, `lookout_animating` |
| `lookout::frame PHOTO` | `lookout_render`, `lookout_snapshot_rgba` |
| `lookout::bake OUT CELL` | `lookout_bake_start`, `lookout_bake_poll` |

Units are SI and degrees on this boundary. Window coordinates are logical pixels.

## Stages and items

Each item is one PR. The items of one stage do not depend on each other, except where the table says so.

| Item | Stage | Contents | Depends on | State |
|---|---|---|---|---|
| Z0 | 0 | The core, tile57, and charttable build with Zig 0.17. | | core builds, tests open (below) |
| Z1 | 1 | `zig build ztk`: the program `lookout-ztk` on a sibling `../ztk`. | Z0 | done |
| Z2 | 1 | The bridge: the commands of the table above. | Z1 | done, no unit tests yet |
| Z3 | 1 | `ztk/app/main.tcl`: the chart, drag to pan, the wheel to zoom, the position, the scale, the zoom buttons. | Z2 | written, not run in a window |
| Z4 | 1 | A gate: `ZTK_HEADLESS=1 lookout-ztk CELL` bakes a cell of `test/cells/` and writes a snapshot. | Z2 | open |
| Z5 | 2 | The surface path, with ztk R1. | R1 | |
| Z6 | 2 | The schemes as CSS of ztk: day, dusk, and night (R4). | Z3 | |
| Z7 | 2 | Pick: a tap gives the features under it in a panel (`lookout_picks_read`). | Z3 | |
| Z8 | 3 | The plugin host on `ztcl::wasm`, with the SDK unchanged, and the day-run bar. | Z2 | |
| Z9 | 3 | The sources as Tcl channels: NMEA 0183, Signal K, replay. | Z8 | |
| Z10 | 3 | The plugin host and WAMR leave the core. | Z8, Z9 | |
| Z11 | 4 | The chart library and the first run: open, import, bake, download. | Z3 | |
| Z12 | 4 | Settings: the mariner settings and the units, as Tcl variables. | Z3 | |
| Z13 | 4 | Bundles: `ztk bundle` for each target, with the package `lookout` in the runtime. | Z5 | |
| Z14 | 5 | A ztk backend of tile57: VectorSurface into the drawing API of ztk, and a canvas for the headless backend. | R14 | |
| Z15 | 5 | charttable, the snapshot path, and the surface path leave Lookout. | Z14 | |

## Z0: Zig 0.17

ztk asks for Zig 0.17.1, so the core, tile57, and charttable moved to it. The changes are the same in each repository:

- `std.builtin.OptimizeMode` has the fields `debug`, `safe`, `fast`, and `small`.
- `b.pathFromRoot`, `b.sysroot`, and `b.args` are gone. The build uses `b.root`, the option `-Dsysroot`, and `addPassthruArgs`. The Xcode scripts pass `-Dsysroot` beside `--sysroot`.
- `@cImport` is gone. Each C header goes through `b.addTranslateC` as a module (`src/cdefs/*.h` in the core).
- The operator `**` is gone. A repeat is `@splat` or a comptime helper `repeated`.
- `@typeInfo(T).@"struct".fields` is `field_names`, `field_types`, and `field_attrs`. A local `fieldList` gives the old list form.
- `Allocator.dupeZ` and `std.fmt.bufPrintZ` are `dupeSentinel` and `bufPrintSentinel`.

State on 2026-12-13, Linux x86_64 with llvmpipe:

- tile57 `zig build test`: passes. charttable `zig build test`: passes.
- The core: `zig build`, `zig build plugins`, and `zig build lib` pass. `zig build test` does not pass: the test "a list and a file read held across a finished scan stay valid through more reads" of `src/chartsets.zig` ends with SEGV, and the run did not end in 600 s. The same tests pass on Zig 0.16.0 at the base commit.
- The branches of tile57 and charttable are local. This session cannot push them.

## Parity

The ztk app replaces a native shell when it passes the day-run bar of AGENTS.md on that platform and has each feature of the reference shell (`apple/LookoutMarine/`): the chart, the chrome, the readouts, pick, the library, the first run, settings, and plugins. The owner approves each replacement.
