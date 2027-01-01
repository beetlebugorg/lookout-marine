---
title: Sources of data
---

# Sources of data

A plugin can bring data to the boat: from an instrument, from a server on board, or from the internet. All of Lookout then uses them, and so do the other plugins.

## Asking for a host

The manifest names each host, and the person sees them before the yes:

```json
{
  "id": "org.example.sounder",
  "name": "My sounder",
  "version": "1.0.0",
  "api": "1.0.0",
  "rights": ["tcp", "write-boat"],
  "hosts": {"tcp": ["local"]},
  "work": true,
  "settings": [
    {"key": "connections", "label": "Connections", "kind": "list", "max": 8, "add": "Add a sounder", "switch": "enabled",
     "fields": [
       {"key": "name", "label": "Name", "kind": "text", "optional": true},
       {"key": "host", "label": "Address", "kind": "text"},
       {"key": "port", "label": "Port", "kind": "number", "min": 1, "max": 65535, "default": 10110},
       {"key": "enabled", "label": "On", "kind": "switch", "default": true}
     ]}
  ]
}
```

`local` is all of the network of the boat. Another host is a name, such as `tides.example.org`. The rights are `tcp`, `udp` with its ports, `http`, and `web-socket`.

## Keeping the connections of the person

The module `lookout` does the work for a list of connections. It dials each one, tries again after 2 seconds, and drops one that is silent for 30 seconds. It also writes the state of each one on the page.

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

## Giving values to the boat

- `publish(source, paths, values, age)` gives all of them together.
- The source is the id of the connection. Lookout takes the first good source, in the order of the person.
- **`age` must be true.** A server can send a value that is an hour old. Say so, and nobody takes it for a live one.
- NaN takes a value back, as when the sounder has no bottom.
- `publishPosition` is for the position, so latitude and longitude always belong together.
- `shipPublish` gives a ship.

## Getting something from the internet

```zig
const lookout = @import("lookout");
const boat = lookout.boat;
var room: [65536]u8 = undefined;

export fn work_init() void {
    _ = boat.httpGet("https://tides.example.org/annapolis.json", answer);
}

fn answer() void {
    if (boat.eventNet() != .closed) return;
    if (boat.eventStatus() != 200) return boat.status("main", .waiting, "No tides now");
    const body = boat.eventData(&room);
    boat.log(body);
}
```

The body comes with `closed`, and the status is 0 when no answer came. A boat is often offline. Keep the last answer with `storeSet`, show how old it is, and try again with a timer.

## Saying how it goes

`status` writes one line on the page of the plugin. A `.notice` also stands on the chart, such as "Plugin Tides: High water at 14:20". Lookout writes the name of the plugin before it.
