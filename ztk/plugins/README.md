# The plugins of Lookout Marine

**[`lookout.wit`](../app/guests/lookout.wit) is the interface, and `wind/` and `laylines/` are the first two plugins with it.** The app has values and their age, the look, the bar, the layer on the chart, and settings. The rest follows with each plugin below. The plugins of today still use the old interface (`docs/docs/developer-guide/plugins/wire.md`).

A plugin is one WebAssembly module and a manifest. It is a program of ztk that can also reach the boat:

| Import | What it gives | Functions |
|---|---|---|
| `tk` | Its panel: buttons, fields, text, a canvas. It is the window API of ztk, with no change | 91 |
| `lookout` | The boat, the ships, a layer on the chart, a number in the bar, alarms, the network, settings | 57 |

So a program that runs in ztk today is a panel of Lookout with no change. The kit for Zig is here, and the ones for Rust, Go, C, and JavaScript come from the generator of ztk.

## A plugin in one picture

```
 the boat ──► work part ── tell ──► panel
              own thread            in its frame on the canvas of Lookout,
              no `tk`               only while it is open
                 │                      │
                 ├─ layer on the chart  ├─ layer on the chart
                 ├─ alarms              │
                 └─ number in the bar   └─ number in the bar
```

The wind plugin has both parts: `app_init` draws the panel, and `work_init` gives the bar its number. The manifest says `"work": true` for a module with `work_init`. `laylines` has no panel: its manifest has no `panel`, and its page in the app shows its settings. A heavy plugin keeps its work off the thread of the screen, so it cannot hold up a finger.

## Events

There is one way for all of them. A function that can cause something takes a callback, and the host calls the plugin back:

```zig
const kit = @import("kit");
const speed = "environment.wind.speedTrue";
var words: kit.tk.Widget = .none;
var room: [32]u8 = undefined;

export fn app_init() void {
    words = kit.tk.label(kit.tk.root());
    kit.tk.pack(words, .top, .none, false, 0, 20);
    _ = kit.boat.watch(&.{speed}, wind);
}

fn wind() void {
    kit.tk.setStr(words, .text, kit.boat.inWords(kit.boat.value(speed), .meters_per_second, &room));
}
```

- One callback runs at a time, and the values stay the same until it returns.
- An event that comes in this time waits.
- What the panel tells the work part while its thread starts also waits.
- A watch calls back at most 10 times each second, with the newest values.
- A callback that ends in a loop is stopped. The plugin stops with it, and its page says so.
- A watch also calls back when a value gets old or goes away, so a plugin never shows an old boat as a live one.

## A layer on the chart

An item is a line, an area, a sign, or a text at places of the earth. The app draws it and moves it with the chart, so a plugin does nothing while a finger moves the chart. This is a line that comes, moves, and goes:

```zig
var line: kit.boat.Item = .none;
line = kit.boat.layerLine(&.{ 38.97, -76.46, 38.99, -76.45 }, .port, 1.5, false);
kit.boat.itemCoordsSet(line, &.{ 38.97, -76.46, 38.99, -76.44 });
kit.boat.itemDelete(line);
```

- What one event draws shows in one frame.
- A color is a name such as `.port`, so it is right by night too.
- A plugin has at most 2,000 items, and all of them go when it stops or loses its right.

## Settings

The manifest names them, and the app draws them on the page of the plugin. The plugin reads one with `kit.boat.setting`, and `kit.boat.settingsWatch` calls it back when the person changes one.

```json
"settings": [
  {"key": "upwind_deg", "label": "Upwind angle", "help": "Half the angle you tack through.",
   "kind": "number", "unit": "deg", "min": 25, "max": 60, "default": 45}
]
```

The kinds are `number`, `switch`, and `text`.

## There is no bus

Plugins talk through the values of the boat. A plugin publishes a path with its own ID, such as `org.example.polar.target`, and another one watches it. The person sees who writes what, and the age and the source come with it. The bus of version 1 had one writer, `nmea0183`, and no reader in this repository.

## Rights

The manifest asks, and the person says yes to each one. A call without its right gives nothing and writes a line into the record of the plugin.

| Right | What the person reads |
|---|---|
| `read-boat`, `write-boat` | Read your instruments. Give values to the boat |
| `read-ships`, `write-ships` | Read the ships around you. Add ships |
| `draw` | Draw on the chart |
| `panel` | Show a panel and a number in the bar |
| `alarm` | Raise alarms |
| `tcp`, `udp`, `http`, `web-socket` | Connect to: and the names of the hosts |
| `store`, `files` | Keep its own data. Read a file that you open for it |

- No plugin can open a window, read the disk, or start a program. The host has no function for it.
- `tk.call` reaches only the commands that a safe interpreter has.
- The memory and the work of each part have a limit. A part that goes over it stops, and the app says so. An endless loop costs the plugin its place and not the app.
- The app draws the name of the plugin above its panel. An alarm is above each plugin.

## Try it

You need Zig 0.17 and the program `ztk`.

```sh
ztk/plugins/build.sh out                     # out/wind.wasm, 13 KB, and out/laylines.wasm, 45 KB
cd ztk && ztk test test/app/guest.test       # what a good plugin and a bad one can do
```

| File | What it has |
|---|---|
| `../app/guests/lookout.wit` | The interface. The app reads this file at its start, so a new function is one line here and one proc in `app/guest.tcl` |
| `kit.tcl`, `kit/` | Writes the Zig kit from the two WIT files, with their comments |
| `wind/` | The wind panel, 110 lines. `../app/guests` has its module and its manifest |
| `laylines/` | The laylines, 102 lines. Version 1 needs 281 |
| `../app/guest.tcl` | The host: the frame, the rights, and each function |
| `../test/app/guest/bad.zig` | A plugin that loops, reads with no right, and wants a file |

## Two decisions

**Who paints the layer?** charttable, in the frame of the chart, as today. The chart is not on the canvas of ztk: charttable draws it on its own thread. A layer that ztk paints on top can come one frame later than the chart, and then a line swims while a finger moves the chart. The plugin does not see this. It has a layer with lines, areas, signs, and texts. When the chart itself goes onto the canvas of ztk one day, no plugin changes.

**One version until the end.** The version is 1.0.0. After the alpha, a function never changes and never goes away. New ones can come. So all six plugins below move over before the alpha, and what they need is in the interface before it is a promise.

## The plugins, in their order

| | Plugin | What it proves | Lines today |
|---|---|---|---|
| 1 | Wind, a new one, in the place of `windline` and `canvasdemo` | A panel, a number in the bar, a line on the chart, at night and on a phone | 24 |
| 2 | `laylines` | Settings, and a layer that follows the boat | 281 |
| 3 | `ownship` | The sign that must never be wrong | 610 |
| 4 | `nmea0183` | The network, and values with a source | 3,188 |
| 5 | `signalk` | WebSocket, and lists of servers | 1,901 |
| 6 | `ais` | The collision alarm. It goes last | 1,764 |

Each one runs beside the old one on the same recording first. It takes over when both give the same. For `signalk` and `nmea0183`, that includes the 57 cases that Cole ran on 25 December. After the sixth one the old interface goes away, with its kit of 6,248 lines.

## What goes away

- The bus, the frames of a plugin canvas, the 18 kinds of events, and all JSON between the app and a plugin.
- The tables. A plugin that wants one builds it in its panel. The list of the ships is a part of the app, and AIS gives it the closest pass as fields of the ship.
- The Zig kit of today. The new one comes from the generator, as for each other language.
