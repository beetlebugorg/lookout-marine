---
id: index
title: The plugin SDK
---

# The plugin SDK

Your plugin declares what it reads. It draws on the chart, publishes values
into the store, or does both. Lookout does the rest: it delivers each
declared input, calls your `draw` function on a timer, puts your scene on
the chart, dials your connections, and stores your settings.

These pages are the reference, and [Names and limits](names.md) lists every name on one
page. [Recipes](../recipes.md) is the same surface
arranged by what you are trying to do, and
[Build your first plugin](../build-your-first.md) walks one plugin from an
empty directory to a chart with a line on it.

## Which way the data flows

Everything a plugin does moves in one of two directions, and the vessel
store sits in the middle.

**In:** `inputs` are values your plugin reads from the store: the current
position, the wind, the AIS targets. Declaring an input subscribes your
plugin to it. A connection brings bytes in from
the network. `onEvent` brings in anything else you asked Lookout for, such as
an HTTP response or a file the mariner opened.

**Out:** your `draw` function puts your scene on the chart. `publish` and the AIS upsert
write values into the store. The status line and alerts go to the person at
the helm.

The store connects plugins to each other: the position `nmea0183` publishes
is the position `ownship` reads as an input. One plugin can read an
instrument and publish what it hears, another can read the store and draw,
and one plugin can do both.

The Zig SDK, `plugins/common/lk2.zig`, defines the API. When these pages and
its doc comments disagree, the code is correct.

## What a plugin declares

`lk.plugin` reads your module and wires only what it finds, so a module with
nothing else registers, starts and does nothing. Every declaration is
optional, and the names are exact: Lookout looks each one up by name, so a
typo like `Setting` is not an error, it is a plugin with no settings.

| Declaration | What it does | Documented in |
|---|---|---|
| `inputs` | subscribes the plugin to store values | [Subscribing to data](subscribing.md) |
| `draw(c)` | describes the scene, on a timer | [Drawing on the chart](drawing.md) |
| `draw_rate_ms` | how often `draw` runs, default 1000 | [Drawing on the chart](drawing.md) |
| `onUpdate()` | runs when an input has a new value or expires, and fills any table | [Subscribing to data](subscribing.md#acting-on-a-value-as-it-arrives) |
| `lk.table(…)` | a dialog the mariner opens from a menu | [Subscribing to data](subscribing.md#filling-a-dialog) |
| `Settings` | settings the mariner can change | [Adding settings](settings.md) |
| `onSettings()` | runs after a settings change | [Adding settings](settings.md) |
| `Connections` | a connection list | [Connecting to instruments](connections.md) |
| `onData(conn, bytes)` | bytes from one connection's socket | [Connecting to instruments](connections.md) |
| `onOpen`, `onClose`, `connectionNote`, `endpoint` | the other connection hooks | [Connecting to instruments](connections.md) |
| `onStart(s)` | runs once at startup | [below](#starting-and-stopping) |
| `onView(v)` | runs when the chart on the screen moves | [Subscribing to data](subscribing.md#reading-the-chart-view) |
| `onBus(topic, from, bytes)` | a frame that another plugin sent | [Subscribing to data](subscribing.md#the-bus) |
| `onEvent(e)` | every event the SDK did not consume | [Handling events](events.md) |
| `onShutdown()` | runs once at shutdown | [below](#starting-and-stopping) |

### Registering the plugin

```zig
const lk = @import("lk2");

comptime {
    lk.plugin(@This());
}
```

### Starting and stopping

You rarely need either hook. Declare `pub fn onStart(s: lk.raw.Start) !void`
to run something once, after the wiring and before the first event; return an
error and the plugin does not start. Declare `pub fn onShutdown() void` for
the last word before the plugin stops. After it returns, Lookout drops every
overlay object the plugin drew, so there is nothing to clean up on the chart.

## A complete plugin

```zig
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
    c.line("windline", &.{ from, to }, .{ .color = .warning, .dash = true });
}
```

That is a complete plugin. The plugin subscribes to both paths. Lookout
records and ages what arrives, calls your `draw` function once a second (the
default; see [Drawing on the chart](drawing.md)), and sends the difference
between this scene and the last. When either value passes its 5 s window the line comes
off the chart and the status reads `no position, no wind`.

This example is in the tree as `plugins/windline/`.

## Limits

- **A misused optional input does not compile.** `get()` on an optional input
  is a compile error that names the two ways out.
- **A misdeclared table cell does not compile.** A row field that names no
  column is a compile error.
- **The limits are fixed arrays.** The scene batch is 256 KiB, an overlay id is
  kept to 48 bytes, and a connection list holds 8 connections.
