---
title: Plugins in Zig
---

# Plugins in Zig

A plugin in Zig becomes a WebAssembly module. Use it when a plugin in Tcl is too slow. Most plugins never need it: begin with [Build your first plugin](build-your-first.md).

## Comparing the speed of Zig and Tcl

The ring of the guide, in both languages. One redraw has 73 points, with their sines and cosines:

| | Zig | Tcl |
|---|---|---|
| A computer with a compiler for WebAssembly at run time | 0.6 to 1.7 ms | 0.9 to 2.4 ms |
| The same computer without it, as on an iPhone | 0.9 to 1.4 ms | 12 to 14 ms |
| The plugin itself | 41 KB | 1.3 KB |

Measured on a cloud computer, x86-64, with no GPU. Nobody has measured it on a phone yet.

Zig is right for a plugin that

- draws hundreds of things again each second,
- decodes a fast stream, such as AIS of a whole coast, or
- does long work with numbers.

You need Zig 0.17.0, the source of Lookout, and Lookout.

## Writing the manifest

Make a folder `ring`. Write this file into it as `manifest.json`:

```json
{
  "id": "org.example.ring-zig",
  "name": "Ring in Zig",
  "version": "1.0.0",
  "api": "1.0.0",
  "rights": ["read-boat", "draw", "panel"],
  "work": true,
  "panel": {"height": 120},
  "settings": [
    {"key": "miles", "label": "Distance", "help": "How far the ring is from the boat.",
     "kind": "number", "unit": "nm", "min": 0.1, "max": 10, "default": 1}
  ]
}
```

- `id` is yours for all time. Start it with a domain that you own.
- `rights` is what the plugin may do. Lookout shows them to the person, and a call without its right does nothing.
- `work` says that the module has a part that always runs.
- `panel` says that it has a panel, and how high it is at its start.
- `settings` is all that you need for a page with this setting.

## Writing the plugin

Write this file into the folder as `main.zig`:

```zig
//! A ring around the boat, at a distance that the person chooses.

const std = @import("std");
const lookout = @import("lookout");
const boat = lookout.boat;
const tk = lookout.tk;

// ---- The part that always runs: the ring on the chart

var ring: lookout.Line = .{ .color = .boat, .dash = true };

export fn work_init() void {
    draw();
    _ = boat.watch(&.{"navigation.position"}, draw);
    _ = boat.settingsWatch(draw);
}

fn draw() void {
    // An old position is no place for a ring.
    const at = lookout.place() orelse return ring.hide();
    // One minute of latitude is one nautical mile.
    const far = lookout.number("miles") / 60;
    var points: [2 * 73]f64 = undefined;
    for (0..73) |i| {
        const angle = std.math.degreesToRadians(@as(f64, @floatFromInt(i)) * 5);
        const north = far * @cos(angle);
        const east = far * @sin(angle);
        points[2 * i] = at[0] + north;
        points[2 * i + 1] = at[1] + east / @cos(std.math.degreesToRadians(at[0]));
    }
    ring.show(&points);
}

// ---- The panel, while it is open

var words: tk.Widget = .none;

export fn app_init() void {
    words = tk.label(tk.root());
    tk.pack(words, .top, .none, false, 0, 40);
    say();
    _ = boat.watch(&.{"navigation.speedOverGround"}, say);
    _ = boat.settingsWatch(say);
}

fn say() void {
    var room: [80]u8 = undefined;
    const speed = boat.value("navigation.speedOverGround");
    if (boat.healthOf("navigation.speedOverGround") != .good or speed < 0.1) {
        return tk.setStr(words, .text, "The boat does not move.");
    }
    const minutes = lookout.number("miles") * 1852 / speed / 60;
    tk.setStr(words, .text, std.fmt.bufPrint(&room, "The ring is {d:.0} minutes away.", .{minutes}) catch return);
}
```

- `work_init` runs one time, when the plugin starts. It draws the ring and says what it wants to hear about.
- `boat.watch` calls `draw` when the position changes, and also when it gets old. So the ring goes away when the GPS stops.
- `ring.show` makes the line at the first call, and moves it at each next one.
- `app_init` runs when the person opens the panel.

## Running it

1. Build the plugin:

   ```sh
   ztk/plugins/make.sh ring
   ```

2. Open its manifest with Lookout:

   ```sh
   lookout-marine ring/manifest.json
   ```

3. Press "Install".

Lookout runs the plugin from your folder until you close the app. **Build it again, and it starts again by itself.** Lookout says so on the chart.

With no instruments at hand, [the test boat](build-your-first.md#sailing-at-your-desk) gives Lookout a position.

## Commands and functions

Each command of the [Plugin reference](reference.md) is a function of `lookout.boat`. Its name has no dashes, and each word after the first begins with a capital letter:

| In Tcl | In Zig |
|---|---|
| `lookout::layer-symbol mark $lat $lon 0 own` | `boat.layerSymbol(.mark, lat, lon, 0, .own)` |
| `lookout::setting-items places` | `var ids = boat.settingItems("places", &out);` and then `while (ids.next())` with each ID |

`out` is an array of bytes that you give, such as `var out: [512]u8 = undefined;`. Keep it as long as you read from it.

## Finding a fault

- When the plugin stops with a fault, its page says why, and so does the terminal.
- `boat.log("text")` writes a line to the terminal.
- After a function that failed, `boat.lastError` says why in one sentence, such as "it has no right to draw".
- The page "What it did" of the plugin shows what Lookout refused.

## Giving the plugin to somebody else

`make.sh` also wrote `ring.lkplug`. That one file is the plugin. Another person opens it with Lookout, reads what it wants to do, and presses "Install". It then starts with each start of the app.

## Keeping connections in Zig

`lookout.Links` does what [`lookout::links`](data.md#keeping-the-connections-of-the-person) does in Tcl, with the same manifest:

```zig
const std = @import("std");
const lookout = @import("lookout");

const Links = lookout.Links(struct {
    /// The key of the list in the manifest
    pub const list = "connections";
    /// What the plugin keeps for each connection
    pub const State = struct {};

    pub fn data(link: *Links.Link, bytes: []const u8) void {
        const meters = std.fmt.parseFloat(f64, std.mem.trim(u8, bytes, " \r\n")) catch return;
        _ = lookout.boat.publish(link.id(), &.{"environment.depth.belowTransducer"}, &.{meters}, 0);
        link.count(1);
    }
});

export fn work_init() void {
    Links.start();
}
```

This one takes each piece as one number. A real stream comes in pieces of any length, and a line can be cut in two. Keep the rest in `State` until its end comes, as `plugins/nmea0183/work.zig` does.

## Building a panel in Zig

`lookout.tk` has the functions of ztk, from `tk.wit`. They run no Tcl. So `call` always fails, and `set-var` is the only way to give a variable to a widget. The wind panel is a full example with a dial: `ztk/plugins/wind/main.zig`.

## Using another language

You can write a plugin in any language that makes WebAssembly. The module `lookout` for Zig is in `ztk/plugins/lookout`. For another language, read [Plugin reference](reference.md): each function is an import of the WebAssembly module `lookout`.
