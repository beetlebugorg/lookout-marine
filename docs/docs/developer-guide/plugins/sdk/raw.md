---
id: raw
title: The raw calls
---

# The raw calls

`lk.raw` has the calls that the rest of the SDK is built on: timers, storage,
HTTP, sockets, files, and the store. Use one when no declaration does the job.
Your inputs, your `draw` function, and your connections go on working beside it.

A raw call never waits. It answers at once with an id, and the result arrives
later in your `onEvent` function. [Handling events](events.md) has the table of
all events.

A call answers -1 when the manifest does not ask for its capability, or when it
runs into a limit. The log of the plugin names it.

Each example below is a whole part of a plugin. Put it into a file that begins
like this:

```zig
const std = @import("std");
const lk = @import("lk2");

comptime {
    lk.plugin(@This());
}
```

## Setting a timer

**Capabilities:** none.

| Call | Answers |
|---|---|
| `timerSet(delay_ms: i64, periodic: bool) i64` | the id of the timer, or -1 |
| `timerCancel(id: i64) void` | |

```zig
var minute: i64 = -1;

pub fn onStart(_: lk.raw.Start) !void {
    minute = lk.raw.timerSet(60_000, true);
    if (minute < 0) return error.NoTimer;
}

pub fn onEvent(e: lk.raw.Event) !void {
    switch (e) {
        .timer => |id| if (id == minute) lk.log(.info, "one more minute", .{}),
        else => {},
    }
}
```

| Limit | Value |
|---|---|
| Delay | 1 ms to 7 days. A value outside is set to the nearest one. |
| Timers of one plugin | 64. The timers of the SDK count too: one for `draw`, one for inputs that expire. |

A periodic timer that comes late does not repeat the ticks that it missed.

## Keeping data for the next start

**Capabilities:** `storage`.

| Call | Answers |
|---|---|
| `storagePut(key, value: []const u8) i32` | 0, or -1. The value is on the disk when the call returns. |
| `storageGet(key, out: []u8) ?[]u8` | the value in `out`, or null when there is none, or when it is longer than `out` |
| `storageSize(key) ?usize` | the length of the value, or null when there is none |
| `storageDelete(key) i32` | 0, or -1 |

```zig
pub fn onStart(_: lk.raw.Start) !void {
    var buf: [16]u8 = undefined;
    const before = if (lk.raw.storageGet("starts", &buf)) |text|
        std.fmt.parseInt(u32, text, 10) catch 0
    else
        0;
    const now = std.fmt.bufPrint(&buf, "{d}", .{before +| 1}) catch return;
    if (lk.raw.storagePut("starts", now) < 0) lk.log(.warn, "the count was not kept", .{});
    lk.log(.info, "start number {s}", .{now});
}
```

| Limit | Value |
|---|---|
| Key | 1 to 128 bytes of printable ASCII, without a quote or a backslash |
| Value | 64 KiB of any bytes. An empty value deletes the key. |
| One plugin | 256 keys, and 1 MiB together |

Write when something changes, and not on each tick: each write goes to the disk.
No other plugin can read your store.

## Fetching from a web server

**Capabilities:** `{"net.http": ["HOST"]}`, with each host that you ask.

| Call | Answers |
|---|---|
| `httpGet(url: []const u8) i64` | the id of the request, or -1 |
| `httpFetch(req: lk.raw.HttpRequest) i64` | the same, with a method, headers, and a range |

| Field of `HttpRequest` | Default | What it is |
|---|---|---|
| `url` | required | `http://` or `https://`, with a host of the manifest |
| `method` | `"GET"` | `"GET"` or `"HEAD"` |
| `headers` | none | a list of `lk.raw.HttpHeader`: `.{ .name = …, .value = … }` |
| `range` | empty | a part of the file, such as `bytes=0-1048575` |

Each request gives one `.http_response`, also when it fails:

| Field of `HttpResponse` | What it is |
|---|---|
| `request` | the id that the call gave you |
| `status` | the status of the server, or 0 when no server answered |
| `body` | the bytes, or nothing after a failure |
| `head` | JSON with the final URL and the headers. After a failure it has an `error`. |
| `header(name) ?[]const u8` | one header, by its name in lower case |

```zig
var wanted: i64 = -1;

pub fn onStart(_: lk.raw.Start) !void {
    wanted = lk.raw.httpFetch(.{
        .url = "https://nomads.ncep.noaa.gov/pub/data/nccf/com/gfs/prod/",
        .range = "bytes=0-1048575",
    });
    if (wanted < 0) lk.say(.degraded, "the request was refused", .{});
}

pub fn onEvent(e: lk.raw.Event) !void {
    const r = switch (e) {
        .http_response => |r| r,
        else => return,
    };
    if (r.request != wanted) return;
    if (r.status != 200 and r.status != 206) {
        lk.say(.degraded, "no weather: status {d}", .{r.status});
        return;
    }
    lk.say(.running, "{d} bytes of {s}", .{ r.body.len, r.header("content-type") orelse "something" });
}
```

| Limit | Value |
|---|---|
| Body | 4 MiB. A longer one fails with `BodyTooLarge`. Ask for it in parts, with `range`. |
| Request | 2048 bytes with its URL and headers |
| At the same time | 4 requests, of all plugins together. The next one answers -1: ask again from a timer. |
| Time | 20 seconds to connect, and 20 seconds for each read |
| Redirects | 5, and only to the same host |

A boat is often without a network. Show it on the status line, and ask again from a
timer that waits longer after each failure.

## Listening on a UDP port

**Capabilities:** `{"net.udp": [10110]}`, with each port that you open.

| Call | Answers |
|---|---|
| `udpOpen(port: u16) i64` | the id of the socket, or -1 |
| `udpSend(id: i64, data: []const u8, address: []const u8, port: u16) i32` | the bytes sent, or -1 |
| `udpClose(id: i64) void` | |

```zig
pub fn onStart(_: lk.raw.Start) !void {
    if (lk.raw.udpOpen(10110) < 0) lk.say(.degraded, "port 10110 is not free", .{});
}

pub fn onEvent(e: lk.raw.Event) !void {
    switch (e) {
        .udp_data => |d| {
            var lines = std.mem.tokenizeAny(u8, d.bytes, "\r\n");
            while (lines.next()) |line| lk.log(.debug, "{s}", .{line});
        },
        else => {},
    }
}
```

One datagram is one event. Lookout never joins two, and never splits one.

| Limit | Value |
|---|---|
| Datagram | 8192 bytes. Lookout drops a longer one whole, and logs it. |
| Port | one of the manifest. Port 0 is refused. |
| Address of `udpSend` | an IP address such as `192.168.1.255`, and not a name |

## Talking over a WebSocket

**Capabilities:** `{"net.ws": ["HOST"]}`. Write `local` for a server on the boat.

[A connection list](connections.md) does all of this for you when the person enters the
address. Use the raw calls for a server that your plugin chooses.

| Call | Answers |
|---|---|
| `wsConnect(url: []const u8, protocols: []const []const u8) i64` | the id of the connection, or -1 |
| `wsSend(id: i64, text: []const u8) i32` | the bytes that wait to go out, or -1 |
| `wsClose(id: i64) void` | |

```zig
const url = "wss://demo.signalk.org/signalk/v1/stream?subscribe=none";
var stream: i64 = -1;
var again: i64 = -1;

pub fn onStart(_: lk.raw.Start) !void {
    stream = lk.raw.wsConnect(url, &.{});
}

pub fn onEvent(e: lk.raw.Event) !void {
    switch (e) {
        .ws_open => |o| if (o.conn == stream) {
            lk.say(.running, "connected", .{});
        },
        .ws_data => |d| if (d.conn == stream) lk.log(.debug, "{d} bytes", .{d.text.len}),
        .ws_closed => |c| if (c.conn == stream) {
            lk.say(.degraded, "closed: {s}", .{c.reason});
            again = lk.raw.timerSet(5_000, false);
        },
        .timer => |id| if (id == again) {
            stream = lk.raw.wsConnect(url, &.{});
        },
        else => {},
    }
}
```

Lookout never connects again by itself, so the example does it after five seconds.

| Limit | Value |
|---|---|
| Message | 1 MiB of text. A binary message is dropped and logged. |
| Waiting to go out | 64 messages or 256 KiB. Over that, `wsSend` answers -1. |
| Request | 1024 bytes with its URL and protocols |

## Opening a TCP connection

**Capabilities:** `{"net.tcp-client": ["HOST"]}`. Write `local` for a device on the boat.

[A connection list](connections.md) is the usual way. It has the settings, the
status, and the reconnect.

| Call | Answers |
|---|---|
| `tcpConnect(hostname: []const u8, port: u16) i64` | the id of the connection, or -1 |
| `tcpSend(id: i64, data: []const u8) i32` | the bytes that wait to go out, or -1 |
| `tcpClose(id: i64) void` | |

```zig
var gateway: i64 = -1;
var rest: lk.Str(512) = .{};

pub fn onStart(_: lk.raw.Start) !void {
    gateway = lk.raw.tcpConnect("192.168.4.1", 10110);
}

pub fn onEvent(e: lk.raw.Event) !void {
    switch (e) {
        .tcp_connected => |id| if (id == gateway) lk.say(.running, "connected", .{}),
        .tcp_closed => |id| if (id == gateway) lk.say(.degraded, "the gateway is gone", .{}),
        // A read can end in the middle of a line.
        .tcp_data => |d| if (d.conn == gateway) for (d.bytes) |byte| {
            if (byte != '\n') {
                rest.append(&.{byte});
                continue;
            }
            lk.log(.debug, "{s}", .{rest.text()});
            rest.clear();
        },
        else => {},
    }
}
```

One event has at most 8192 bytes. `tcpClose` gives no `.tcp_closed`, as you asked
for it yourself.

## Reading a file that the person opened

**Capabilities:** `files`, and the endings in `file_types` of the manifest:
`"file_types": [".grib2"]`.

| Call | Answers |
|---|---|
| `fileRead(handle: i64, offset: i64, out: []u8) ?[]u8` | the bytes from `offset`, nothing at the end of the file, or null after an error |
| `fileWrite(handle: i64, data: []const u8) i32` | the bytes added at the end, or -1 |
| `fileClose(handle: i64) void` | |

```zig
pub fn onEvent(e: lk.raw.Event) !void {
    const f = switch (e) {
        .file_opened => |f| f,
        else => return,
    };
    defer lk.raw.fileClose(f.handle);
    var head: [4]u8 = undefined;
    const got = lk.raw.fileRead(f.handle, 0, &head) orelse return;
    if (std.mem.eql(u8, got, "GRIB")) {
        lk.say(.running, "{s}, {d} bytes", .{ f.name, f.size });
    } else {
        lk.say(.degraded, "{s} is not a GRIB file", .{f.name});
    }
}
```

There is no call that opens a file by its name. The person chooses the file, and
Lookout gives your plugin a handle. `f.name` has no folder. `fileWrite` works only
where `f.writable` is true.

| Limit | Value |
|---|---|
| Open files | 8 for one plugin |
| One read | 1 MiB |
| Endings | 8, in lower case with the dot. A chart file is never offered. |

## Reading a path that is no input

**Capabilities:** `vessel.read`.

Declare an [input](subscribing.md) when you know the path. Use `subscribeAlso` for a
path that you learn while the plugin runs, such as one from a setting.

| Call | Answers |
|---|---|
| `lk.subscribeAlso(extra: []const []const u8) i32` | the number of all paths, or -1 |
| `lk.raw.pathValues(payload: []const u8) []const PathValue` | the values of a `.store_changed` |

A `PathValue` has the `path`, the time `ts_ms`, and the age `age_ms`. Its value is in
`number() ?f64` or `position() ?[2]f64`, with the latitude first. `removed()` is true when
no source has a value any more.

```zig
pub fn onStart(_: lk.raw.Start) !void {
    _ = lk.subscribeAlso(&.{"environment.inside.temperature"});
}

pub fn onEvent(e: lk.raw.Event) !void {
    switch (e) {
        .store_changed => |payload| for (lk.raw.pathValues(payload)) |v| {
            if (v.removed()) {
                lk.log(.info, "{s} is gone", .{v.path});
            } else if (v.number()) |n| {
                lk.log(.info, "{s} is {d}", .{ v.path, n });
            }
        },
        else => {},
    }
}
```

:::warning Do not use `lk.raw.subscribePaths` beside declared inputs
Lookout keeps one list of paths for each plugin, and a new list takes the place of
the old one. `lk.raw.subscribePaths` then stops your own inputs. `lk.subscribeAlso`
sends both.
:::

Call it again on `.grants_changed`: a permission that was off and is on again brings back
only the declared inputs.

A plugin has at most 16 paths, `lk.max_subscribe_paths`. With more, the call answers
-1 and changes nothing.

## Calls below a declaration

These calls do what a declaration does already. They are for a library that is built
on `lk.zig`, without `lk2.zig`. In a plugin, use the way on the right.

| Raw | Use this |
|---|---|
| `registerPlugin(P)` | `lk.plugin(@This())` |
| `subscribePaths`, `aisSubscribe`, `targets(payload)`, `Target`, `Target.hasPosition` | [`lk.subscribeNumber`, `lk.subscribePosition`, `lk.subscribeAis`](subscribing.md) |
| `viewSubscribe`, `viewBox(payload)` | [`onView`](subscribing.md#reading-the-chart-view) |
| `Publish`, `Publish.initFrom`, `AisUpsert`, `AisUpsert.initFrom`, `publishJson`, `aisUpsertJson` | [`lk.Publish`, `lk.Upsert`](publishing.md) |
| `Overlay` with `Overlay.shipSymbol`, `Overlay.symbolPick`, `Overlay.shipPolyline`, and `overlayJson` | [`draw`](drawing.md) |
| `tableDeclareJson`, `tableUpdateJson` | [`lk.table`](subscribing.md#filling-a-dialog) |
| `raiseAlert`, `raiseAlertKeyed`, `alertJson` | [`lk.alert`, `lk.alertKeyed`](alerts.md) |
| `status`, `statusJson` | [`c.status`, `lk.say`](drawing.md#posting-the-status-line) |
| `logf`, `logMsg` | [`lk.log`](alerts.md) |
| `granted(payload, cap)` | nothing: the SDK stops and starts what a permission covers |
| `cfgStr`, `cfgInt` | [`lk.settings`](settings.md) |

## Writing and reading JSON

`Buf` writes JSON into memory of your own. It never fails in the middle: look at
`overflowed` at the end. `Buf` escapes what `str` writes, and `num` writes a number that is
not finite as `null`.

| Call | What it does |
|---|---|
| `Buf.init(buffer: []u8) Buf` | begins an empty text |
| `raw(text)`, `print(fmt, args)` | writes text as it is |
| `str(s)`, `num(v)` | writes a JSON string, or a number |
| `bytes() []const u8` | what is written |
| `jstr(v)`, `jnum(v)`, `jint(v)`, `jbool(v)` | a value of `std.json` as a text, an `f64`, an `i64`, or a `bool`, or null for another kind |

```zig
pub fn onStart(_: lk.raw.Start) !void {
    var memory: [128]u8 = undefined;
    var b = lk.raw.Buf.init(&memory);
    b.raw("{\"name\":");
    b.str("GALLEON");
    b.raw(",\"draft\":");
    b.num(1.8);
    b.raw("}");
    if (b.overflowed) return;
    const v = try std.json.parseFromSliceLeaky(std.json.Value, lk.scratch(), b.bytes(), .{});
    lk.log(.info, "{s}", .{lk.raw.jstr(v.object.get("name").?) orelse "no name"});
}
```

## Staying inside the budgets

Each plugin has the same budgets, and a manifest cannot ask for more. The status line
shows `throttled` with the name of the budget when your plugin runs into one.

| Budget | Value | What happens over it |
|---|---|---|
| Sent bytes | 1 MiB each second, for TCP, UDP, and WebSocket together | the call answers -1 |
| Log lines | 10 each second, and 20 at once | Lookout drops the lines and counts them |
| Events that wait | 1024 | Lookout drops the next ones and counts them |
| Memory | 64 MiB | memory cannot grow |
| One call of your code | 1 second | Lookout stops the plugin and starts it again |

A plugin that fails starts again after 1 second, then after 5, then after 30. After the
third time, it stays off. Five minutes without a failure give it all three tries back.
