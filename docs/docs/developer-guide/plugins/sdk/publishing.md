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

## Keeping to one receiver of a stream

A gateway joins all instruments of the boat in one stream, and it can carry two GPS
receivers. If you publish each position, the last one wins, and the boat jumps between
two antennas. `lk.Hold` keeps each value on one source. Make an enum of the values that
you publish, and put the table into the state of the connection:

<!-- around: fn speedOf(_: []const u8) ?f64 { return 1; } fn talkerOf(_: []const u8) []const u8 { return "GP"; } HERE -->

```zig
const Value = enum { speed };

pub const Connections = lk.connections(.{
    .key = "gateways",
    .group = "Gateways",
    .State = struct { hold: lk.Hold(Value) = .{} },
});

pub fn onData(conn: *Connections.Connection, bytes: []const u8) void {
    const mps = speedOf(bytes) orelse return;
    const who = lk.sourceId(talkerOf(bytes));
    const now = lk.monoMs();
    if (!conn.state.hold.take(.speed, who, .sent, now, now)) return;
    var p = lk.Publish.from(conn);
    p.number("navigation.speedOverGround", mps);
    _ = p.send();
}
```

- **The first source that sends a value holds it.** `take` answers false for each other
  one, and you leave its value out.
- **Another source gets the value after five seconds** in which the holder was silent.
- **`.sent` goes before `.derived`.** Use `.derived` for a value that you made from
  others, such as a true heading from a magnetic one. A compass that knows true north
  then takes the value at once, and yours waits.
- **`drop` gives the value back** when its source says that it has none. It answers true
  when this source was the holder, with the same kind as in `take`. Send `clear` then.

`lk.sourceId` makes a number of type `lk.SourceId` from the name. Keep this one, not the name.

Two receivers with the same name are one source for `lk.Hold`, and the boat still jumps.
Two GPS receivers can both say `GP`. When the stream has something better to tell them
apart, use that for the name.

The fourth argument of `take` is the time at which the value was measured. Give the time
of now when the instrument does not say it. Leave out a sentence that comes again with
its old time and its old place: that receiver hangs, and would hold the value for ever.

## Making a true heading from a magnetic one

A chart needs true north, and most small boats have only a magnetic compass. The
difference is the variation of the place, and a GPS often sends it. `lk.Variation` keeps
the last one for an hour:

<!-- around: var variation: lk.Variation = .{}; fn heard(p: *lk.Publish, magnetic: f64, east: ?f64) void { HERE } -->

```zig
if (east) |deg| variation.set(deg, lk.monoMs());
if (variation.get(lk.monoMs())) |deg|
    p.number("navigation.headingTrue", lk.trueHeading(magnetic, deg));
```

The variation is in degrees, and east is positive. With no variation, publish no true
heading: the number would look right, and could be wrong by twenty degrees.

## Leaving out your own transponder

A second AIS receiver on board hears your own transponder, and sends it as a ship. That
ship is on top of you and rings the collision alarm. `lk.Echo` knows it from a real ship
that has the same MMSI, such as a tender:

<!-- around: var echo: lk.Echo = .{}; fn heard(at: lk.Point, own_mmsi: ?u32, ship: lk.Target) void { HERE } -->

```zig
echo.here(at.lat, at.lon, lk.monoMs());   // for each position of your boat

const lat = if (ship.at) |p| p.lat else null;
const lon = if (ship.at) |p| p.lon else null;
if (ship.mmsi == own_mmsi and echo.hides(lat, lon, lk.monoMs())) return;
```

`hides` is true when the ship is within 50 m of a place where your boat was in the last
minute. Each other ship stays, also one with your number.

Call `hides` only for a ship with your number, as above. For a message with no place,
such as the name of the ship, it gives its last answer again.

`lk.mmsiOf(text)` reads the MMSI that a person typed in a setting. It takes nine digits,
with or without spaces, and answers null for anything else.

## The limits

A `Publish` batch has room for 4096 bytes, and an `Upsert` batch for 8192 bytes.
An overflow drops the whole batch and logs it. A target's name is cut at 32
bytes.
