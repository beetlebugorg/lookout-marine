---
id: build-your-first
title: Build your first plugin
sidebar_position: 3
---

# Build your first plugin

You are going to draw a dashed line on a chart: one nautical mile downwind from
the boat, taken off the chart the moment the wind or the fix goes stale. It is
twenty-four lines of Zig, header comment included.

Small as it is, it has the shape every drawing plugin has. You declare what you
read off the boat and you describe what you want on the chart. Lookout owns
everything else: the subscription, the staleness window, the redraw timer, the
difference between this picture and the last one, and the status line Lookout
shows.

The walkthrough is in Zig, the language of the plugin SDK.

## Before you start

- **Zig 0.17.0**, exactly this version, from
  [ziglang.org/download](https://ziglang.org/download/). Lookout's build is Zig,
  and so is the walkthrough.
- **A checkout of Lookout.** Note the commit you are on: the ABI is unstable,
  and this is what you will pin to.
- **The plugin runtime.** Build it once, with `scripts/build-wamr.sh`. On Linux,
  name the platform: `scripts/build-wamr.sh linux-x64`. It needs CMake.
- **A Vulkan driver, on Linux.** A computer with no graphics card can draw with
  the one in software: `apt install mesa-vulkan-drivers`.

You need no chart. The build brings one of Annapolis.

<!-- not here: plugins/downwind/; plugins/downwind/main.zig; test/annapolis.nmea -->

## Making the plugin and seeing it on a chart

Two commands make a plugin and draw it. The first writes the files. Give it an
id and a name:

```sh
zig build new-plugin -- org.example.downwind "Downwind line"
```

The second builds the plugin and runs it over a chart, with a simulated boat in
the harbour of Annapolis. The boat has a position, wind, and traffic:

```sh
zig build try-plugin -Dplugins=true
```

The first build takes some minutes, most of them for the chart engine. After a
change of the plugin it takes some seconds.

Open `try-plugin.png`. An orange dashed line goes out from the boat to the
northeast, to where the wind blows. The red and the green lines are from the
laylines, a plugin of Lookout.

![The orange dashed line of the new plugin, between the red and the green layline](../../img/detail/downwind-line.webp)

Change `lk.nm(1)` to `lk.nm(2)` in `plugins/downwind/main.zig`, and run the
second command again. The line is longer.

The rest of this page explains each part.

## Laying out the plugin directory

A plugin is a directory with two files in it.

```
plugins/downwind/
  manifest.json     who it is, and what it may do
  main.zig          the module
```

Those names are fixed by Lookout's build: `zig build plugins` reads
`manifest.json` for the plugin's id, compiles `main.zig`, and installs the pair
into `zig-out/plugins` as `<id>.wasm` and `<id>.manifest.json`. That pair, in one
directory, is what the host loads.

## Writing the manifest

```json
{
  "id": "org.example.downwind",
  "name": "Downwind line",
  "version": "0.1.0",
  "api": 1,
  "capabilities": ["vessel.read", "overlay.draw"]
}
```

Use your own domain in the id. `name` and `version` are optional. Lookout shows
both when a person installs your plugin. `api` must be 1; the host refuses
anything else. Leave `capabilities` out and your plugin is granted
nothing, which for this one means it cannot draw.

A **capability** is a permission. Most of what your module can ask the host to do
sits behind one. Logging, the clocks and the timers do not. The host checks
every call against this list. Here you are asking for the two you need: read boat
data, and draw. You are not asking for `net.tcp-client` or `alerts.raise`, so if
you called either it would be refused.

Ask for the least you need. Refusals cost you nothing today beyond a `-1` and a
log line, but [the rules](rules.md#a-refused-call-returns--1-and-logs) explain
why you want to find them in the harness rather than at sea.

Later you will want the settings block, which puts your own controls in the
mariner's settings window. Declare it as a Zig struct and check it against the
manifest in a test. See
[adding settings](sdk/settings.md).
[The wire protocol](wire.md#the-manifest) has every other manifest field.

## Writing the module

`plugins/common/lk2.zig` is the plugin SDK. You import it as `lk2`.

```zig
//! Downwind line: one dashed line downwind from own ship.
//!
//! The whole plugin. The library subscribes, ages both values against the
//! 5 s window, runs `draw` once a second, and takes the line off the chart and
//! says which instrument is missing when either one goes stale.

const lk = @import("lk2");

comptime {
    lk.plugin(@This());
}

pub const inputs = struct {
    pub const boat = lk.subscribePosition("navigation.position", .{});
    pub const twd = lk.subscribeNumber("environment.wind.directionTrue", .{ .label = "wind" });
};

pub fn draw(c: *lk.Chart) void {
    const from = inputs.boat.get();
    // The wind direction is where the wind blows FROM, so downwind is the
    // reciprocal.
    const to = from.destination(inputs.twd.get() + 180, lk.nm(1));
    c.line("downwind", &.{ from, to }, .{ .color = .warning, .dash = true });
}
```

Four things in that listing are the shape of every drawing plugin you will
write.

- **`lk.plugin(@This())` at container scope.** It registers your plugin. It
  reads what your module declares, here `inputs` and `draw`, and wires only
  that. A declaration you leave out costs nothing.
- **The `inputs` block subscribes your plugin to both paths.** Lookout
  records every value that arrives and stamps its age. Each input accepts a
  freshness window, `max_age_ms`; neither declaration sets one here, so both
  use the default of 5 seconds. Lookout calls your `draw` function only while
  both values are younger than their window. When one is not, Lookout takes
  the line off the chart and posts `no position, no wind`. The
  `.label = "wind"` is the word in that list, in place of the path's last
  segment.
- **Your `draw` function draws its entire view, every call.** Lookout
  compares it with the last one and sends the difference. An object you did
  not draw this call is taken off the chart. There is no delete call and no
  batch to build.
- **Anything that outlives an event is a global.** `lk.scratch()` is reset the
  moment your function returns. There is no heap, no free list and nothing to
  reclaim, so a pointer you keep past the end of a call is a use-after-free
  nothing will catch. See
  [state lives in globals](rules.md#state-lives-in-globals).

`draw` runs on the SDK's timer at 1 Hz, not on every value. Boat data
arrives at up to 10 Hz, and redrawing at that rate makes the core rebuild vertex
buffers ten times a second for a line nobody can see move. It is also the only
way to notice that a fix went stale, because staleness is time passing rather
than an event that arrives. Declare `pub const draw_rate_ms: i64 = 250` when you
draw something that has to move smoothly.

That rate is for the picture, and nothing else should hang off it. Work that
has to keep up with the boat goes in `pub fn onUpdate() void`, which the SDK
calls as soon as an input has a new value.

[The plugin SDK](sdk/index.md) is the full surface: the other input kinds, the
symbol and area calls, the settings struct, connections, and publishing.

## Compiling the plugin

`zig build plugins` builds every directory of `plugins/` that has a `main.zig`,
so yours is built with the others. It checks your manifest with the same code as
Lookout. When the manifest is wrong, the build stops and says why, for example
`there is no capability "overlay.drow"`.

```sh
zig build plugins
ls zig-out/plugins/
# org.example.downwind.manifest.json
# org.example.downwind.wasm
```

Your plugin can also live in a repository of its own. Building it there is one
command:

```sh
zig build-exe -target wasm32-freestanding -Osmall -fno-entry -rdynamic \
    --dep lk2 -Mroot=main.zig -Mlk2=/path/to/lookout-marine/plugins/common/lk2.zig
```

`-fno-entry` because a plugin has no `main`, and `-rdynamic` so the linker keeps
what `lk.plugin` declared. The command emits `root.wasm`. Rename it to
`<id>.wasm`, put `<id>.manifest.json` beside it, and Lookout will load it. Copying
`plugins/common/` into your own project works too: `lk2.zig` and the three files
under it import only `std`.

The module is about 85 KB.

To make a package of it, give the manifest and the module to the pack tool:

```sh
/path/to/lookout-marine/zig-out/bin/lookout-plugin-pack manifest.json root.wasm
```

## Running the plugin in the harness

The **dev harness** is Lookout's chart core running offscreen with the real
plugin host inside it, plus a loopback TCP server that plays a recorded NMEA log
to whichever plugin dials it. It is the fastest way to see your plugin work, and
it needs no app and no boat.

`zig build try-plugin` runs it with the log and the plugins of this build. To
give it a log of your own, or other plugins, build it and call it yourself:

```sh
zig build plugin-dev -Dplugins=true
zig run tools/nmea_gen.zig -- test/annapolis.nmea      # write the replay log, once

./zig-out/bin/lookout-plugin-dev \
    --chart ~/Charts/ENC_ROOT/US5MD1MC/US5MD1MC.pmtiles \
    --plugins zig-out/plugins \
    --replay test/annapolis.nmea --rate 20 --until 60 \
    --view -76.4767,38.9763,15 --png downwind.png --print status
```

Point `--chart` at a chart of yours, an ENC `.000` file or a baked `.pmtiles`
file, and `--view` at the water of that chart. The plugins load in sorted filename order, the `nmea0183` plugin
dials the loopback server, and the log plays at twenty times real time.

The plugin directory must hold a publishing plugin as well as yours.
`zig-out/plugins` already carries `nmea0183`, which is what reads the replay
and fills the store your inputs read from. A directory holding only your
plugin sits at `waiting for position, wind` forever, because nothing is
publishing.

Your plugin's lines in that run:

```
plugin org.example.downwind [info] status {"state":"starting","detail":"waiting for position, wind"}
plugin org.example.downwind [info] started (Downwind line, source 22)
t=   19.0s [info] org.example.downwind: status {"state":"running","detail":""}
...
overlay: 17 object(s)
  org.example.downwind/downwind: polyline warning 2 pts dashed
plugin org.example.downwind: live, 0 denied call(s), status {"state":"running","detail":""}
replay: 61 group(s), 275 line(s), 60.0 s at 20x, 1 connection(s)
frames: 14 rendered, 1 alert(s) raised
```

Read four things there.

- **`waiting for position, wind`** is the SDK, before either value has
  arrived. It names both, and it names them from the input declarations. Once
  the fix and the wind sentence have both landed inside their windows, the
  plugin goes to `running`. The `t` stamps are replay seconds, and `--rate`
  scales the log against the real staleness clocks, so the exact second moves
  with the rate; [the dev harness](dev-harness.md) explains.
- **The empty detail** is your `draw` saying nothing. Call `c.status(…)` in it
  and your own words appear there instead.
- **The object inventory** near the end says what is actually on the chart,
  under the id the host gave it: `<your plugin id>/<your object id>`.
- **The status** says when a permission is missing, for example "not drawing:
  permission to draw on the chart is off". Look there first when nothing is on
  the chart. `denied call(s)` stays 0 then, because the SDK asks before it calls.

`downwind.png` is the chart with your overlay drawn on it. Open it. It is the
only way to find out that your line is in the wrong place, or the wrong colour,
or a thousand miles away because you swapped a lat and a lon.

The exit code is 0 only if a frame rendered, each plugin loaded, and none
trapped.

[The dev harness](dev-harness.md) has every flag, the delta streams, and how to
turn a run like this into a regression test.

## Installing the plugin in Lookout

`zig build plugins` also writes a package, `zig-out/packages/org.example.downwind.lkplug`.
A package is one file that holds your manifest and your module. It is what you
give to another person.

Open the settings, go to Plugins, and choose **Install a plugin**. You can also
drop the package on the chart. Lookout shows what the plugin may do, in one
sentence for each capability, and installs it when you agree. The plugin draws at
once, with no restart.

To install a newer copy, install the new package. Lookout shows which permissions
the new copy adds.

## Running the plugin from the build directory

While you change the plugin, you can let Lookout load it from `zig-out/plugins`.
Two environment variables do that.

```sh
export LOOKOUT_PLUGINS=/path/to/lookout-marine/zig-out/plugins
export LOOKOUT_NMEA=127.0.0.1:10110
open apple/build-mac/Build/Products/Debug/LookoutMarine.app   # or Run from Xcode
```

[The macOS page](../macos.md) covers building that app if you do not have it
yet.

`LOOKOUT_PLUGINS` names a directory of `<id>.wasm` + `<id>.manifest.json`
pairs. Plugins load while a chart opens, so open one: a fresh install with no
chart shows no plugins until you do, and `LOOKOUT_OPEN=/path/to/chart.pmtiles`
opens one at launch. `LOOKOUT_NMEA` is
configuration that the host owns: it reaches
the `nmea0183` plugin in its start config, and points it at your multiplexer or
at a server replaying a log. An app that wants control of loading instead calls
`lookout_plugins_load(h, dir)` and leaves the variable unset.

Nothing serves that port by itself. Point it at your gateway if you have one
on the network, or replay the test log:

```sh
# serve test/annapolis.nmea on 10110, one sentence every 100 ms
while true; do
  (while IFS= read -r l; do printf '%s\r\n' "$l"; sleep 0.1; done \
    < test/annapolis.nmea) | nc -l 10110
done
```

A plugin that fails to load is logged and skipped, so Lookout still opens.
The reason is on stderr, and `open` detaches from your terminal: launch the
binary inside the app bundle directly, or pass `open --stderr /tmp/lookout.log`
and tail the file. You will see:

```
plugin org.example.downwind [error] load failed: ...
plugin host [error] plugins: org.example.downwind not loaded: the manifest is refused: there is no capability "overlay.drow"
```

On the iOS simulator, which reads paths on the host machine, the same directory
works through `SIMCTL_CHILD_LOOKOUT_PLUGINS`. On an iOS device there is no import
path at all, so only plugins bundled with Lookout can run.

## What to read next

[Recipes](recipes.md) is a dozen more things a plugin can do, each with a
complete short listing: a setting, a guard ring, AIS traffic, a connection list,
an alarm, storage. [The plugin SDK](sdk/index.md) is the reference for
everything those recipes call.

The plugins that ship with Lookout are the worked examples, in rising order of
difficulty: `laylines` draws two lines from the same two values as yours;
`ownship` draws the boat and keeps a track between calls; `nmea0183` opens
sockets the mariner configures, reassembles a stream and publishes; `signalk`
does the same from a JSON protocol over two transports; `ais` adds settings, an
alarm and pick payloads.

Before you copy one, read [the rules](rules.md). Every rule there is a mistake
that costs a mariner something at sea.
