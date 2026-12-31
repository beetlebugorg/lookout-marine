//! Signal K over TCP or a WebSocket, from one or more servers, on the interface 1.0.0 of the
//! plugins.
//!
//! A Signal K server on the boat collects each instrument that it can reach. It sends the
//! values as small JSON texts that name a path and a value. This plugin knows the paths of
//! the boat among them (`delta.zig`) and gives them on. The module `lookout` keeps the connections.
//!
//! EACH SERVER IS A SOURCE. The app takes the first one with a good value, in the order of
//! the person.
//!
//! INSIDE ONE SERVER `$source` IS THE SOURCE. A server without priorities sends the values of
//! each receiver that it hears. The first one holds a value until it is silent for five
//! seconds (`common/hold.zig`).
//!
//! A text that is no JSON, a path that nobody needs, and a ship with no MMSI go away without
//! a word: a real stream has all three all the time.
//!
//! The values get the time of this computer and not the one of the server, which can replay a
//! log. The values that a server sends from its memory at the start are as old as they are.
//! Without that, each new connection makes a dead instrument look alive (`delta.cachedAgeMs`).

const std = @import("std");
const lookout = @import("lookout");
const nav = @import("nav");
const delta = @import("delta.zig");
const transport = @import("transport.zig");
const boat = lookout.boat;

const Links = lookout.Links(struct {
    pub const list = "servers";
    pub const address: []const []const u8 = &.{ "host", "port", "websocket" };
    pub const counts = "deltas";
    pub const none = "It has no server yet";
    pub const State = Stream;

    pub fn changed(link: *Links.Link) void {
        var room: [40]u8 = undefined;
        const s = &link.state;
        const text = std.mem.trim(u8, link.field("mmsi", &room), " \t");
        s.mmsi = nav.mmsiOf(text) orelse 0;
        s.no_mmsi = text.len > 0 and s.mmsi == 0;
        s.kind = if (std.mem.eql(u8, link.field("websocket", &room), "1")) .ws else .tcp;
    }

    pub fn dial(link: *Links.Link, c: boat.Callback) boat.Handle {
        var host_room: [254]u8 = undefined;
        var port_room: [16]u8 = undefined;
        var url: [320]u8 = undefined;
        const host = std.mem.trim(u8, link.field("host", &host_room), " \t");
        const port = std.fmt.parseInt(u16, link.field("port", &port_room), 10) catch 0;
        if (link.state.kind == .tcp) return boat.tcp(host, port, c);
        return boat.webSocket(transport.wsUrl(&url, host, port) orelse return .none, c);
    }

    /// Signal K 1.8.2: a server sends nothing until somebody asks. The stream starts here,
    /// and nothing of the last connection belongs to it.
    pub fn opened(link: *Links.Link) void {
        const s = &link.state;
        s.framer = transport.Framer.init(s.kind, &s.doc);
        s.self_len = 0;
        s.own_mmsi = 0;
        s.own_echo = .{};
        s.fixes = .{};
        s.hello_ms = null;
        s.opened_ms = monoMs();
        s.heard = false;
        // One message of a WebSocket is one document, so it needs no end of a line.
        _ = link.send(if (s.kind == .ws) transport.subscribe_body else transport.subscribe_all);
    }

    /// A hello can leave the name of the boat out. Then nothing says which values are ours,
    /// and only the ships come through.
    pub fn note(link: *Links.Link) []const u8 {
        const s = &link.state;
        if (s.heard and s.self_len == 0) return "own ship not named";
        return if (s.no_mmsi) "your MMSI is not nine digits" else "";
    }

    pub const data = read;
});

/// What the stream of one server needs from one event to the next
const Stream = struct {
    doc: [transport.max_doc]u8 = undefined,
    framer: transport.Framer = .{ .buf = &.{} },
    kind: transport.Kind = .tcp,
    heard: bool = false,
    /// The name of our boat, from the hello
    self_room: [128]u8 = undefined,
    self_len: usize = 0,
    /// The MMSI of the boat, or 0. A server that names the boat by a UUID sends its own
    /// transponder back as a ship.
    own_mmsi: u32 = 0,
    /// Where the boat was in the last minute. An echo of our transponder stands there, and a
    /// real ship with our MMSI does not.
    own_echo: nav.Echo = .{},
    /// The last places of each GPS, to find one that hangs
    fixes: delta.Fixes = .{},
    /// The clock of the server in its hello, and ours when the stream opened. The two say how
    /// old a value from the memory of the server is.
    hello_ms: ?i64 = null,
    opened_ms: i64 = 0,
    /// These two outlive a new connection to the same server. It sends the last value of each
    /// source again then, in no order, and the boat stays where it was.
    hold: nav.Hold(delta.Path) = .{},
    variation: nav.Variation = .{},
    /// The number of our own transponder, as the person wrote it, or 0
    mmsi: u32 = 0,
    no_mmsi: bool = false,

    fn age(s: *const Stream, at_ms: ?i64) i64 {
        return delta.cachedAgeMs(s.hello_ms, at_ms, monoMs() - s.opened_ms);
    }
};

/// What nobody needs. Only `delta.zig` counts it.
var counts: delta.Counts = .{};
var arena: std.heap.ArenaAllocator = .init(std.heap.wasm_allocator);

export fn work_init() void {
    Links.start();
}

fn monoMs() i64 {
    return @intFromFloat(boat.clock() * 1000);
}
fn seconds(ms: i64) f64 {
    return @as(f64, @floatFromInt(ms)) / 1000;
}

fn read(link: *Links.Link, bytes: []const u8) void {
    const s = &link.state;
    var docs = s.framer.feed(bytes);
    while (docs.next()) |doc| {
        link.count(1);
        s.heard = true;
        _ = arena.reset(.{ .retain_with_limit = 256 * 1024 });
        switch (delta.parse(arena.allocator(), doc, s.self_room[0..s.self_len], &counts)) {
            .hello => |hello| {
                if (hello.self_id.len > 0 and hello.self_id.len <= s.self_room.len) {
                    @memcpy(s.self_room[0..hello.self_id.len], hello.self_id);
                    s.self_len = hello.self_id.len;
                }
                s.hello_ms = hello.at_ms;
            },
            .own => |updates| own(link, updates),
            .target => |ship| {
                // An echo of our transponder stands where our boat was. A ship with our
                // number at another place is a real one.
                const ours = ship.mmsi != 0 and (ship.mmsi == s.own_mmsi or ship.mmsi == s.mmsi);
                if (ours and s.own_echo.hides(ship.lat, ship.lon, monoMs())) continue;
                const nan = std.math.nan(f64);
                _ = boat.shipPublish(link.id(), ship.name orelse "", &.{
                    @floatFromInt(ship.mmsi),
                    ship.lat orelse nan,
                    ship.lon orelse nan,
                    ship.sog orelse none(ship, "no_sog"),
                    ship.cog orelse none(ship, "no_cog"),
                    ship.heading orelse none(ship, "no_heading"),
                    seconds(s.age(ship.at_ms)),
                    nan,
                    nan,
                    nan,
                    nan,
                    nan,
                    nan,
                });
            },
            .ignored => {},
        }
    }
}

/// A value that did not come. Infinity when the ship says that it has none now, and NaN when
/// the report says nothing about it, so the last one stays.
fn none(of: anytype, comptime says: []const u8) f64 {
    return if (@hasField(@TypeOf(of), says) and @field(of, says)) std.math.inf(f64) else std.math.nan(f64);
}

fn own(link: *Links.Link, updates: delta.Updates) void {
    const s = &link.state;
    if (updates.mmsi) |mmsi| s.own_mmsi = mmsi;
    var out: lookout.Values = .{ .source = link.id() };
    const nan = std.math.nan(f64);
    const now = monoMs();
    // The variation first: a compass can send it behind the heading in one text.
    for (updates.slice()) |u| {
        if (u.path != .variation or u.value != .number) continue;
        const at = now - s.age(u.at_ms);
        if (s.hold.take(u.path, u.source, .sent, at, now)) s.variation.set(u.value.number, at);
    }
    for (updates.slice()) |u| {
        if (u.path == .variation) continue;
        // The place gets old then, so the chart says it and the alarm comes.
        if (s.fixes.repeats(u)) continue;
        const age = s.age(u.at_ms);
        const ours = if (u.value == .none) s.hold.drop(u.path, u.source, u.kind) else s.hold.take(u.path, u.source, u.kind, now - age, now);
        if (!ours) continue;
        const true_path = delta.Path.heading_true.text();
        switch (u.value) {
            .number => |v| {
                out.add(u.path.text(), v, seconds(age));
                // No variation, no true heading: `ownship` says so.
                if (u.path != .heading_mag) continue;
                const deg = nav.trueHeading(v, s.variation.get(now) orelse continue) orelse continue;
                if (s.hold.take(.heading_true, u.source, .derived, now - age, now)) out.add(true_path, deg, seconds(age));
            },
            .position => |g| {
                s.own_echo.here(g.lat, g.lon, now - age);
                out.at(g.lat, g.lon, seconds(age));
            },
            // The server knows the path and has no value for it.
            .none => {
                if (u.path == .position) _ = boat.publishPosition(link.id(), nan, nan, 0) else out.add(u.path.text(), nan, 0);
                // The true heading that came out of this one goes with it.
                if (u.path == .heading_mag and s.hold.drop(.heading_true, u.source, .derived)) out.add(true_path, nan, 0);
            },
        }
    }
    out.send();
}
