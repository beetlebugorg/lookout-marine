---
id: publishing
title: Publishing data
---

# Publishing data

**Capabilities:** `vessel.publish`, and `ais.publish` for targets.

A plugin that reads an instrument publishes what it hears, and every plugin
can then read it as an input. The position `nmea0183` publishes is the
position `ownship` draws.

<!-- around: pub fn onUpdate() void { const mps: f64 = 1; const lat: f64 = 1; const lon: f64 = 1; const cog: f64 = 1; const at = lk.Point{ .lat = 1, .lon = 1 }; HERE } -->
```zig
var p = lk.Publish.begin();
p.number("navigation.speedOverGround", mps);
p.position("navigation.position", .{ .lat = lat, .lon = lon });
p.clear("environment.wind.speedTrue");   // held by this source, no value right now
_ = p.send();

var u = lk.Upsert.begin();
u.target(.{ .mmsi = 899000101, .at = at, .sog_mps = mps, .cog_deg = cog });
_ = u.send();
```

Both batches are stamped with Lookout's wall clock, which is what the store
ages against. `send` answers the number of values Lookout took, or -1 when
the manifest did not ask for the capability; an empty batch is not sent and
answers 0.

`clear` is for an instrument that reports having no value, which is
different from one that went quiet. A depth sounder that loses the bottom
says so: if your plugin simply stops publishing, the last depth stays on the
chart until it ages out, five seconds of a number you know is wrong. `clear`
drops it at once, and when another source holds the path, the store elects
that one. It withdraws only your own value; no source can hold a path
against another. The Signal K plugin does this when a server sends an
explicit null.

Everything crossing the boundary is SI: metres and metres per second,
whatever the wire format reported. Bearings are degrees true. Convert for
display only, in the text a mariner reads.

## Publishing for one connection

A plugin with [a connection list](connections.md) publishes for the connection that
heard the value. Use `from` in place of `begin`:

<!-- around: pub const Connections = lk.connections(.{ .key = "k", .group = "g", .State = struct {} }); fn speedOf(_: []const u8) ?f64 { return 1; } HERE -->

```zig
pub fn onData(conn: *Connections.Connection, bytes: []const u8) void {
    const mps = speedOf(bytes) orelse return;
    var p = lk.Publish.from(conn);
    p.number("navigation.speedOverGround", mps);
    _ = p.send();
}
```

Each connection is then a source of its own. When two of them have the same value, the
chart takes the one that stands first in the list of the person. It goes to the next one
when the first is quiet for five seconds. With `begin`, the two would write over each
other, and the boat would jump between two receivers.

`lk.Upsert.from(conn)` does the same for AIS targets. The person can then switch one
receiver off, and the targets of the other one stay.

## The limits

A `Publish` batch has room for 4096 bytes, and an `Upsert` batch for 8192 bytes.
An overflow drops the whole batch and logs it. A target's name is cut at 32
bytes.
