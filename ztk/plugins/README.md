# The plugins of Lookout Marine

**[`lookout.wit`](../app/guests/lookout.wit) is the interface. All plugins of the app use it.** Only the apps from before still load version 1 of each one (`docs/docs/developer-guide/plugins/wire.md`).

A plugin is one WebAssembly module and a manifest. It is a program of ztk that can also reach the boat:

| Import | What it gives | Functions |
|---|---|---|
| `tk` | Its panel: buttons, fields, text, a canvas. It is the window API of ztk, with no change | 91 |
| `lookout` | The boat, the ships, a layer on the chart, a number in the bar, alarms, the network, settings | 55 |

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

The kinds are `number`, `switch`, `text`, and `list`. A list has items with fields of their own, such as the gateways of a boat, and the app draws the page of each item. `../app/guests/nmea0183.json` has one.

## A source of data

A plugin that reads instruments gives the values to the boat with `publish`, and the ships with `ship-publish`. The kit keeps the connections of the person: it dials each one, tries again after 2 seconds, drops one that is silent for 30, and writes its state on the page. The plugin reads the bytes:

```zig
const Links = kit.Links(struct {
    pub const list = "connections";                 // the key of the list in the manifest
    pub const State = struct { line: Line = .{} };  // what each connection keeps
    pub fn data(link: *Links.Link, bytes: []const u8) void {
        link.count(1);
        _ = kit.boat.publish(link.id(), &.{"environment.depth.belowTransducer"}, &.{4.2}, 0);
    }
});
export fn work_init() void { Links.start(); }
```

- Each connection is a source. The app takes the first one with a good value, in the order of the person.
- NaN takes a value back. A value that nobody repeats gets old by itself.
- A plugin that does not keep up gets the pieces of a stream together. At 4 MB it stops, and its page says why.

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
| `store` | Keep its own data |

- No plugin can open a window, read the disk, or start a program. The host has no function for it.
- `tk.call` reaches only the commands that a safe interpreter has.
- The memory and the work of each part have a limit. A part that goes over it stops, and the app says so. An endless loop costs the plugin its place and not the app.
- The app draws the name of the plugin above its panel. An alarm is above each plugin.

## The record of what a plugin did

Each plugin has a page "What it did". It has each value that the plugin read or gave, each server that it reached with the number of bytes, each alarm, and each thing that it was not allowed. The names are in it, and never a value: no position, and no more of a URL than its server.

| | |
|---|---|
| Where | `plugin-record.jsonl` in the folder of `settings.json`. A file has 1 MB at most, and four older ones stay |
| A line | One JSON object: the plugin, the SHA-256 of its module, what it did, how many times, and how many bytes |
| How often | The first time gives a line at once. The next times count, and one line has the sum each hour |
| Against a change | `prev` has the SHA-256 of the line before, and `sig` the Ed25519 signature of the line. The page checks each line when it opens |

A line that somebody changed, added, or took out of the middle shows on the page. Who owns the computer can still throw the whole record away, or cut its end off. A plugin has no way to the file (`app/guest/record.tcl`).

## Try it

You need Zig 0.17 and the program `ztk`.

```sh
ztk/plugins/build.sh out                     # out/wind.wasm, 13 KB, and the others
cd ztk && ztk test test/app/guest.test       # what a good plugin and a bad one can do
```

| File | What it has |
|---|---|
| `../app/guests/lookout.wit` | The interface. The app reads this file at its start, so a new function is one line here and one proc in `app/guest.tcl` |
| `kit.tcl`, `kit/` | Writes the Zig kit from the two WIT files, with their comments |
| `wind/` | The wind panel, 110 lines. `../app/guests` has its module and its manifest |
| `laylines/` | The laylines, 98 lines. Version 1 needs 281 |
| `../../plugins/nmea0183/work.zig` | NMEA 0183 in 180 lines. It shares its parser with version 1 until that one goes |
| `../../plugins/signalk/work.zig` | Signal K over TCP and WebSocket, 220 lines, with the same `kit.Links` for its connections |
| `../../plugins/ownship/work.zig` | The boat, its two lines, and its track, 150 lines. `kit.Line` and `kit.Sign` show, move, and hide a drawing |
| `../../plugins/ais/work.zig` | The ships on the chart and the collision alarm. The ruling is `../../plugins/ais/judge.zig`, the same file for version 1 |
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

Each one runs beside the old one on the same recording first. It takes over when both give the same. For `signalk` and `nmea0183`, that includes the odd cases of `test/core/odd.sh`. After the sixth one the old interface goes away, with its kit of 6,248 lines.

The settings that a person made for version 1 come along, so nobody types an address again (`guest::Inherit`).

## What goes away

- The bus, the frames of a plugin canvas, the 18 kinds of events, and all JSON between the app and a plugin.
- The tables. A plugin that wants one builds it in its panel. The list of the ships is a part of the app, and AIS works out the closest pass for its alarms.
- The Zig kit of today. The new one comes from the generator, as for each other language.
