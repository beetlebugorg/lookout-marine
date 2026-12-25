---
id: connections
title: Connecting to instruments
---

# Connecting to instruments

**Capabilities:** `{"net.tcp-client": ["local"]}`, or `{"net.ws": ["local"]}`, plus
`vessel.publish` and `ais.publish` for what you put in the stores.

A connection is a TCP or WebSocket link to an instrument on the network. The
mariner adds connections in the settings window and switches them on and off
there. Lookout opens each socket, reconnects when it drops, and shows its
status. The plugin parses what arrives.

You write one declaration and one function, `onData`. Lookout does the rest: the
list in the settings, a socket for each connection, the next try after a failure,
the switch, and the status of each connection.

<!-- not here: plugins/sounder/; plugins/sounder/main.zig; plugins/sounder/manifest.json -->

## Reading an instrument from start to end

This plugin reads a depth sounder that sends the depth in meters, one number on each
line. Make its two files first:

```sh
zig build new-plugin -- org.example.sounder "Depth sounder"
```

Replace `plugins/sounder/main.zig`:

```zig
//! Depth sounder: reads an instrument that sends the depth in meters, one
//! number on each line.

const std = @import("std");
const lk = @import("lk2");

comptime {
    lk.plugin(@This());
}

pub const Connections = lk.connections(.{
    .key = "sounders",
    .group = "Depth sounders",
    .status_empty = "no sounders",
    .rate_noun = "depth",
    .columns = .{ .port = .{ .label = "Port", .min = 1, .max = 65535, .default = 4001 } },
    // The network can cut a line in two, so its start waits here for the rest.
    .State = struct { line: lk.Str(32) = .{} },
});

pub fn onOpen(conn: *Connections.Connection) void {
    conn.state.line.clear(); // what the last stream left behind
}

pub fn onData(conn: *Connections.Connection, bytes: []const u8) void {
    for (bytes) |byte| {
        if (byte != '\n') {
            conn.state.line.append(&.{byte});
            continue;
        }
        const text = std.mem.trim(u8, conn.state.line.text(), " \r");
        const depth = std.fmt.parseFloat(f64, text) catch null;
        if (depth) |meters| if (meters >= 0 and meters < 12_000) {
            var p = lk.Publish.from(conn);
            p.number("environment.depth.belowTransducer", meters);
            _ = p.send();
            conn.count(1);
        };
        conn.state.line.clear();
    }
}
```

And `plugins/sounder/manifest.json`. The list in it says what a person fills in:

```json
{
  "id": "org.example.sounder",
  "name": "Depth sounder",
  "version": "0.1.0",
  "api": 1,
  "capabilities": [{"net.tcp-client": ["local"]}, "vessel.publish"],
  "settings": {
    "groups": [
      {
        "label": "Depth sounders",
        "tab": "connections",
        "list": {
          "key": "sounders",
          "switch_key": "enabled",
          "item_fields": [
            {"key": "name", "label": "Name", "kind": "text", "optional": true},
            {"key": "host", "label": "Address", "kind": "text", "default": ""},
            {"key": "port", "label": "Port", "kind": "number", "min": 1, "max": 65535, "default": 4001},
            {"key": "enabled", "label": "On", "kind": "toggle", "default": true}
          ]
        }
      }
    ]
  }
}
```

Three lines of the module are easy to forget, and each one is about a wrong number on
the chart:

- **`conn.state.line`** keeps the start of a line. TCP cuts where it likes, so `3.4`
  can arrive as `3.` and `4`.
- **`onOpen`** throws that start away. If the stream breaks after a `7` and the next one
  begins with `2.5`, the depth is otherwise 72.5 m.
- **`lk.Publish.from(conn)`** says which connection the value came from. See
  [Two connections with the same value](#two-connections-with-the-same-value).

To try it with no instrument, let a small server send a depth each second:

```python
import socket, time

server = socket.create_server(("127.0.0.1", 4001))
stream, _ = server.accept()
while True:
    stream.sendall(b"3.4\r\n")
    time.sleep(1)
```

Build the plugin with `zig build plugins -Dplugins=true`, and start the app with
`LOOKOUT_PLUGINS` set to the full path of `zig-out/plugins`. Open a chart: Lookout loads
the plugins of that variable with the first one. Then press **Boat data**, and add a
sounder with the address `127.0.0.1`. The bar shows a depth of 3.4 m.

## The declaration

Every connection has a name, an address, a port, and an on switch, and Lookout owns
those fields. `Extra` adds fields of your own, such as the `websocket` below.

<!-- around: pub fn onData(_: *Connections.Connection, _: []const u8) void {} HERE -->
```zig
pub const Connections = lk.connections(.{
    .key = "gateways",
    .group = "NMEA gateways",
    .footer = "Give the address of your instrument network's gateway.",
    .empty = "No gateways yet.",
    .add_label = "Add Gateway",
    .status_empty = "no gateways",
    .rate_noun = "msg",
    .columns = .{
        .port = .{
            .label = "Port",
            .desc = "Most WiFi gateways serve NMEA 0183 on port 10110.",
            .min = 1,
            .max = 65535,
            .default = 10110,
        },
    },
    .Extra = struct {
        websocket: lk.Flag = .{ .label = "WebSocket", .default = false },
    },
    .State = struct { line: lk.Str(96) = .{} },
});
```

| Option | Default | What it does |
|---|---|---|
| `key` | required | the config key the connection list arrives under |
| `group` | required | the section heading in the settings window |
| `tab` | `.connections` | which settings tab the group lands on |
| `footer`, `empty`, `add_label` | empty | the list's own wording in the settings window |
| `discover` | empty | the DNS-SD services a shell browses the boat's network for |
| `columns` | the SDK's wording | words the four standard fields and sets the port's range |
| `Extra` | `struct {}` | fields beyond the four, declared like a settings group |
| `State` | `struct {}` | per-connection state the plugin keeps: a framer, a parser, an identity |
| `reconnect_ms` | `2_000` | delay before a dropped connection is retried |
| `unreachable_after` | `3` | failed connects in a row before a connection reads as unreachable |
| `idle_ms` | `30_000` | a connected stream that sends nothing for this long is closed and dialled again. `0` switches this off, for an instrument that is silent for longer |
| `status_ms` | `2_000` | how often the status is rebuilt, and the window a rate is averaged over |
| `rate_noun` | `"msg"` | what `conn.count` counts, for the status: `42 msg/s` |
| `status_empty` | `"nothing configured"` | the plugin's detail when the mariner has added no connections |
| `no_answer_detail` | `"check the address"` | what a connection says once it reads as unreachable |
| `idle_detail` | `"no data, reconnecting"` | what a connection says when it was closed for silence |
| `refused_detail` | `"the host refused this address"` | what a connection says when Lookout would not open its WebSocket |
| `refused_detail_tcp` | `"the address is outside what this plugin may dial"` | the same for TCP |

The Zig SDK keeps its buffers fixed, so a connection list holds up to 8
connections, more than a boat's instrument network needs. Each connection is
matched to its socket by an id Lookout assigns, so editing one never disturbs
another's stream. Only an address change, a column change, a pause or a
delete closes a socket.

The extra columns are declared like settings fields: `lk.Flag` is a switch,
`lk.Num` a number with a range, `lk.Text` a text field. `lk.Text` carries
`label`, `desc`, `default` and `optional`; optional means no default.

## Being found without an address

A source that announces itself over DNS-SD can be added without the mariner
typing anything. Name the service types your list accepts, and a shell browses
for them while the settings window is open, offering each answer above the Add
button with the address it answered on.

<!-- around: pub fn onData(_: *Connections.Connection, _: []const u8) void {} HERE -->
```zig
pub const Connections = lk.connections(.{
    .key = "servers",
    .group = "Signal K servers",
    .discover = &.{.{ .service = "_signalk-ws._tcp", .set = "{\"websocket\":true}" }},
    // …
});
```

A row added from a find takes the service's name, host name and port. `set` is
a JSON object of the other columns it takes, and it is what makes a find
dialable when the address alone is not: a Signal K server announces its
websocket on port 3000, and a row that took that port with `websocket` off
would dial the web page. Every key must name a column of this list, and every
value must be that column's kind, or the manifest is refused.

THE HOST NAME IS WHAT IS KEPT, not the address behind it. A lease turns over
and the address changes; the name still reaches the same machine.

A list may name four service types at most. Every shell browses through its own
platform: NetService on macOS and iOS, NsdManager on Android, Avahi on Linux and
DnsServiceBrowse on Windows. The Apple shells also have to name the type in
`NSBonjourServices`, so a service type the application does not ship is not
browsable there.

A find carries the host NAME on macOS, iOS, Linux and Windows. Android is the
exception: NsdManager never exposes the SRV target, so a row added there holds
the address the service answered on.

## Two connections with the same value

A boat can have two sounders, or a GPS on each of two gateways. Send each value from
its connection, and Lookout keeps them apart:

<!-- around: pub const Connections = lk.connections(.{ .key = "k", .group = "g", .State = struct {} }); pub fn onData(conn: *Connections.Connection, _: []const u8) void { HERE p.number("a.b", 1); _ = p.send(); _ = u.send(); } -->
```zig
var p = lk.Publish.from(conn);
var u = lk.Upsert.from(conn);
```

The connection that is higher in the list of the mariner wins while its value is fresh.
After five seconds with no new value, the next one takes over. With `lk.Publish.begin()`
all connections count as one source, and the number on the chart jumps between the
instruments.

`conn.place()` is the place in that list, counted from 1.

## The hooks

| Hook | When |
|---|---|
| `onData(conn, bytes)` | bytes from one connection's socket. Required |
| `onOpen(conn)` | a stream came up. Clear what the last one left in `state`, and send a subscription |
| `onClose(conn)` | a stream ended |
| `connectionNote(conn)` | a phrase to add after the connection's rate |
| `endpoint(conn)` | where to dial, when it is not the connection's host and port |

`endpoint` returns an `lk.Endpoint`:
`.{ .tcp = .{ .host = …, .port = … } }`, `.{ .ws = url }`, or
`.{ .refused = "why" }`. A refused connection stops retrying and shows that
sentence as its status.

<!-- around: pub const Connections = lk.connections(.{ .key = "k", .group = "g", .Extra = struct { websocket: lk.Flag = .{ .label = "WebSocket", .default = false } } }); pub fn onData(_: *Connections.Connection, _: []const u8) void {} fn buildUrl(_: *Connections.Connection) []const u8 { return "ws://a"; } HERE -->
```zig
pub fn endpoint(conn: *Connections.Connection) lk.Endpoint {
    if (!conn.cols.websocket) return .{ .tcp = .{ .host = conn.host.text(), .port = conn.port } };
    return .{ .ws = buildUrl(conn) };
}
```

## The connection object

Every hook receives the same connection object. Its fields are what the
mariner filled in plus your own columns and state; its methods talk to the
socket and the status line.

| Field | Type | What it is |
|---|---|---|
| `id` | `lk.Str(32)` | Lookout's id for the connection. It survives an edit |
| `name` | `lk.Str(48)` | what the mariner calls it. May be empty |
| `host` | `lk.Str(128)` | |
| `port` | `u16` | |
| `enabled` | `bool` | false means paused |
| `cols` | the `Extra` values | `f64`, `bool` or a fixed string per field |
| `state` | the `State` struct | the plugin's own. It starts anew when the mariner changes the address or a column, or switches the connection on. After a broken stream it keeps what it had |

`lk.Str(n)` is a fixed string: `.text()` reads it, `.set` and `.append`
write it and cut at the capacity, `.clear()` empties it, and `.full()` says
whether a write was cut.

| Call | What it does |
|---|---|
| `conn.label()` | the mariner's name, or the address |
| `conn.connected()` | true while the stream is up |
| `conn.send(bytes)` | write to this connection's stream |
| `conn.count(n)` | count `n` of whatever this connection carries, for the rate |
| `conn.place()` | the place in the list, from 1 |
| `conn.setDetail(fmt, args)` | add a phrase to this connection's status line |
| `Connections.all()` | every connection the mariner has, in the order the settings window shows |
| `Connections.byId(id)` | one connection, or null |

Lookout posts the plugin's status line and one status item per connection:
`connected`, `reconnecting`, `unreachable`, `paused`, `no_address` or
`refused`. The plugin's own line counts what is up:
`2 of 3 connected, 44 msg/s`. `conn.count` is what feeds the rate. Count a value
only after you could read it: with a rate of 0, the app says "Connected. Nothing comes
yet.", and the mariner looks at the port.

In the manifest, `local` means the network of the boat: the private IP addresses,
`localhost`, and names that end in `.local`. Lookout looks at the text of the address
and refuses each other name, also one that leads to a private address.

Reference: [lists](../wire.md#lists-a-group-the-mariner-adds-rows-to) and
[status items](../wire.md#status-items-one-line-per-row).
