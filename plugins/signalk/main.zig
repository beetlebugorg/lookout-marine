//! Signal K over TCP or a websocket, from one or MORE servers.
//!
//! Signal K is the open marine data standard. A server on the boat collects
//! every instrument it can reach and streams the values as deltas: small
//! JSON documents that name a path and a value. This plugin opens the stream,
//! maps the paths it knows onto the host's own, and publishes them.
//!
//! Every server the mariner keeps is a row of the `servers` setting. The
//! library owns the connections end to end: the socket, the reconnect clock,
//! the pause switch and each row's line in the settings window. This file is
//! the protocol and nothing else: what to send when a stream opens, and what
//! each document means.
//!
//! EACH SERVER PUBLISHES AS ITSELF. The store keeps one source per row, so two
//! servers carrying the same path are arbitrated by its election in the
//! mariner's list order: the top row holds a path while its values are fresh,
//! and the one below it takes over when they go stale.
//!
//! INSIDE ONE SERVER `$source` IS THE SOURCE. A server without priorities sends
//! the values of each receiver it hears. The first one holds a value until it is
//! silent for five seconds; `lk.Hold` has the rule.
//!
//! A document that is not JSON, a path outside the vocabulary and a vessel
//! with no MMSI are counted and dropped without a log line, because a real
//! stream carries all three continuously.
//!
//! TIMESTAMPS. Published values are stamped with the host's wall clock, not
//! with the ISO-8601 time a delta carries. The store measures staleness
//! against the host clock, and a server replaying a log would otherwise
//! publish values that are already stale. The values a server sends from its
//! memory when the stream opens are the exception: they are stamped as old as
//! they are, because each reconnect would else make a dead instrument look
//! alive. `delta.cachedAgeMs` has the rule.

const std = @import("std");
const lk = @import("lk2");
const delta = @import("delta.zig");
const transport = @import("transport.zig");
const cfg = @import("config.zig");

comptime {
    lk.plugin(@This());
}

pub const Connections = cfg.Connections;
const Connection = Connections.Connection;

/// Longest websocket URL built for a connection: the scheme, an address of up
/// to 253 bytes, a port and the spec's path.
var url_buf: [320]u8 = undefined;

/// What the mapping threw away, counted for the whole plugin. The count is a
/// diagnostic, so one number over every server is what a reader wants.
var counts: delta.Counts = .{};

/// Where a connection is dialled. The two transports differ here and nowhere
/// else.
pub fn endpoint(conn: *Connection) lk.Endpoint {
    if (!conn.cols.websocket) return .{ .tcp = .{ .host = conn.host.text(), .port = conn.port } };
    const url = transport.wsUrl(&url_buf, conn.host.text(), conn.port) orelse
        return .{ .refused = "the address is too long for a websocket URL" };
    return .{ .ws = url };
}

/// A TCP stream starts with NO subscription — Signal K 1.8.2 fixes the initial
/// policy at `none` — so a client that sends nothing receives nothing after
/// the hello. The stream really starts here.
pub fn onOpen(conn: *Connection) void {
    const s = &conn.state;
    // A partial document and an identity from the last connection have nothing
    // to do with this one.
    s.framer = transport.Framer.init(kind(conn), &s.doc);
    s.self_id.set("");
    s.own_mmsi = 0;
    s.own_echo = .{};
    s.fixes = .{};
    s.hello_ms = null;
    s.opened_ms = lk.monoMs();
    // A websocket message is already one document, so the CR LF the TCP
    // framing needs would be two bytes of noise inside it.
    _ = conn.send(if (conn.cols.websocket) transport.subscribe_body else transport.subscribe_all);
}

pub fn onData(conn: *Connection, bytes: []const u8) void {
    const s = &conn.state;
    if (s.framer.buf.len == 0) s.framer = transport.Framer.init(kind(conn), &s.doc);
    var it = s.framer.feed(bytes);
    while (it.next()) |doc| {
        conn.count(1);
        switch (delta.parse(lk.scratch(), doc, s.self_id.text(), &counts)) {
            // A hello with no `self`, or one too long to keep, leaves the
            // identity empty. An empty identity matches no context, so own
            // ship stays unpublished and the connection's line says so.
            .hello => |hello| {
                const id = hello.self_id;
                if (id.len > 0 and id.len <= cfg.max_identity) s.self_id.set(id);
                s.hello_ms = hello.at_ms;
            },
            .own => |ups| publishOwn(conn, ups),
            .target => |target| {
                // An echo of our transponder stands where our boat was. A
                // ship with our number at another place is a real one.
                if (target.mmsi != 0 and (target.mmsi == s.own_mmsi or target.mmsi == lk.mmsiOf(conn.cols.mmsi.text()))) {
                    if (s.own_echo.hides(target.lat, target.lon, lk.monoMs())) continue;
                }
                upsert(conn, target);
            },
            .ignored => {},
        }
    }
}

/// A hello may leave `self` out. Deltas then carry a concrete vessel URN that
/// nothing can match against own ship, and only the AIS targets get through.
pub fn connectionNote(conn: *Connection) []const u8 {
    if (conn.rate > 0 and conn.state.self_id.len == 0) return "own ship not named";
    return mmsiNote(conn);
}

/// A number that is not an MMSI hides nobody, and the row says so.
fn mmsiNote(conn: *Connection) []const u8 {
    const text = conn.cols.mmsi.text();
    return if (std.mem.trim(u8, text, " \t").len > 0 and lk.mmsiOf(text) == null) "your MMSI is not nine digits" else "";
}

fn kind(conn: *Connection) transport.Kind {
    return if (conn.cols.websocket) .ws else .tcp;
}

/// How old a value from this stream is.
fn ageOf(conn: *Connection, at_ms: ?i64) i64 {
    const s = &conn.state;
    return delta.cachedAgeMs(s.hello_ms, at_ms, lk.monoMs() - s.opened_ms);
}

fn publishOwn(conn: *Connection, ups: delta.Updates) void {
    if (ups.mmsi) |mmsi| conn.state.own_mmsi = mmsi;
    const hold = &conn.state.hold;
    var p = lk.Publish.from(conn);
    const now = p.ts;
    const mono = lk.monoMs();
    // The variation first: a compass can send it behind the heading in one
    // document.
    for (ups.slice()) |u| {
        if (u.path != .variation or u.value != .number) continue;
        const at = mono - ageOf(conn, u.at_ms);
        if (hold.take(u.path, u.source, .sent, at, mono)) conn.state.variation.set(u.value.number, at);
    }
    for (ups.slice()) |u| {
        if (u.path == .variation) continue;
        // Its place gets old in the store, so the chart says it and the alarm comes.
        if (conn.state.fixes.repeats(u)) continue;
        const age = ageOf(conn, u.at_ms);
        const ours = if (u.value == .none)
            hold.drop(u.path, u.source, u.kind)
        else
            hold.take(u.path, u.source, u.kind, mono - age, mono);
        if (!ours) continue;
        p.ts = now - age;
        switch (u.value) {
            .number => |v| {
                p.number(u.path.text(), v);
                // No variation, no true heading: ownship says so.
                if (u.path != .heading_mag) continue;
                const variation = conn.state.variation.get(mono) orelse continue;
                const deg = lk.trueHeading(v, variation) orelse continue;
                if (hold.take(.heading_true, u.source, .derived, mono - age, mono))
                    p.number(delta.Path.heading_true.text(), deg);
            },
            .position => |g| {
                conn.state.own_echo.here(g.lat, g.lon, mono - age);
                p.position(u.path.text(), .{ .lat = g.lat, .lon = g.lon });
            },
            // The server holds the path and has no value for it.
            .none => {
                p.clear(u.path.text());
                // The true heading that came out of this one goes with it.
                if (u.path == .heading_mag and hold.drop(.heading_true, u.source, .derived))
                    p.clear(delta.Path.heading_true.text());
            },
        }
    }
    _ = p.send();
}

fn upsert(conn: *Connection, target: delta.TargetFields) void {
    var u = lk.Upsert.from(conn);
    u.ts -= ageOf(conn, target.at_ms);
    var t = lk.Target{
        .mmsi = target.mmsi,
        .at = if (target.lat != null and target.lon != null)
            lk.Point{ .lat = target.lat.?, .lon = target.lon.? }
        else
            null,
        .sog_mps = target.sog,
        .cog_deg = target.cog,
        .heading_deg = target.heading,
        .no_sog = target.no_sog,
        .no_cog = target.no_cog,
        .no_heading = target.no_heading,
    };
    if (target.name) |n| t.name_str.set(n);
    u.target(t);
    _ = u.send();
}
