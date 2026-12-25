---
id: events
title: Handling events
---

# Handling events

A [raw call](raw.md) is a request, and `onEvent` is where the answer
arrives.
`lk.raw.httpGet` asks for a page, `lk.raw.timerSet` asks for a tick,
`lk.raw.subscribePaths` asks for store changes: the response to each lands in
your `onEvent` function. A file the mariner opens with your plugin arrives
there too.

Your declared surface never does. Inputs, the draw timer, settings and
connections handle their own events, so a plugin that makes no raw calls and
claims no file types never hears `onEvent` fire.

| Event | Has | Arrives after |
|---|---|---|
| `.timer` | the id, `i64` | `lk.raw.timerSet` |
| `.http_response` | `HttpResponse` | `lk.raw.httpGet` or `httpFetch`. One for each request, also after a failure |
| `.udp_data` | `UdpData`: `sock`, `bytes` | `lk.raw.udpOpen`, for each datagram |
| `.ws_open` | `WsOpen`: `conn`, `protocol` | `lk.raw.wsConnect` |
| `.ws_data` | `WsData`: `conn`, `text` | the same, for each message |
| `.ws_closed` | `WsClosed`: `conn`, `code`, `reason` | the end of it. `code` 0 means that it never opened, and `reason` says why |
| `.tcp_connected` | the id, `i64` | `lk.raw.tcpConnect` |
| `.tcp_data` | `TcpData`: `conn`, `bytes` | the same, for each read |
| `.tcp_closed` | the id, `i64` | the other side closed it, or it never opened |
| `.file_opened` | `FileOpened`: `handle`, `name`, `size`, `writable` | the person opened a file of your `file_types` |
| `.store_changed` | JSON, for `lk.raw.pathValues` | `lk.subscribeAlso`, with only the paths that are no input |
| `.grants_changed` | JSON, for `lk.raw.granted` | the start, and each change of a permission |

An event with an id says which call it answers. Compare the id with the one that you
kept: the timers of the SDK do not arrive here, but two requests of your own do.

These events exist too, and the SDK takes them when you declare what they are for:

| Event | Goes to |
|---|---|
| `.config_changed` | `Settings` and `onSettings`. It never arrives in `onEvent`. |
| `.ais_changed` | `lk.subscribeAis` |
| `.view_changed` | `onView` |
| `.bus_data` | `onBus`, with `BusData`: `topic`, `from`, `bytes` |
| `.table_open`, `.table_closed` | `lk.table` |
| `.shutdown` | `onShutdown`. It never arrives in `onEvent`. |

The bytes and texts of an event are gone when your function returns. Copy what you
keep into a global, such as an `lk.Str(n)`.

```zig
const lk = @import("lk2");

comptime {
    lk.plugin(@This());
}

/// Every event the SDK did not consume.
pub fn onEvent(e: lk.raw.Event) !void {
    switch (e) {
        .http_response => |r| lk.log(.info, "{d}, {d} bytes", .{ r.status, r.body.len }),
        else => {},
    }
}
```
