//! The plugins: the app has their modules, each in a frame of its window and in a thread,
//! and this file is their place in the core. The broker keeps sockets, alarms, values, and
//! stored data by the number of a plugin, and checks each call against its rights.

const std = @import("std");
pub const broker = @import("broker.zig");
const natives = @import("broker/natives.zig");
pub const store = @import("store.zig");
pub const aisstore = @import("aisstore.zig");

/// How many places of its own a guest can give values from, such as its connections.
/// The first one is the guest itself.
pub const places = 17;

pub const Serve = natives.Serve;

/// What the person allowed: the names of the capabilities, and how far each one goes.
const Grants = struct {
    name: []const u8 = "",
    caps: []const []const u8 = &.{},
    tcp: []const []const u8 = &.{},
    udp: []const u16 = &.{},
    http: []const []const u8 = &.{},
    ws: []const []const u8 = &.{},
};

/// What happened to a connection. `status` is that of an answer of HTTP, or the code
/// that a WebSocket closed with.
pub const News = struct {
    pub const Kind = enum(c_int) { opened, data, closed };
    id: []const u8,
    handle: i64,
    kind: Kind,
    status: i32 = 0,
    data: []const u8 = "",
};

const Guest = struct {
    id: []const u8,
    grants: std.json.Parsed(Grants),
    state: broker.Plugin,
    /// Its last end was a fault.
    broke: bool = false,
};

pub const Guests = struct {
    br: *broker.Broker,
    /// A source that comes later gives way to one before it.
    next_source: store.SourceId = 1,
    /// One that had a fault stays, as an alarm of it can still wait for an answer.
    all: std.ArrayList(*Guest) = .empty,
    /// The event that `next` gave last. The caller reads from it.
    last: ?broker.Event = null,

    pub fn deinit(s: *Guests) void {
        if (s.last) |e| s.br.freeEvent(e);
        while (s.all.items.len > 0) s.close(s.all.items[0].id, null);
        s.all.deinit(s.br.alloc);
    }

    fn find(s: *Guests, id: []const u8) ?*Guest {
        for (s.all.items) |g| if (std.mem.eql(u8, g.id, id)) return g;
        return null;
    }

    /// `grants` is a `Grants` in JSON. An open one starts again with the new ones.
    pub fn open(s: *Guests, id: []const u8, grants: []const u8) !void {
        const a = s.br.alloc;
        var parsed = try std.json.parseFromSlice(Grants, a, grants, .{ .allocate = .alloc_always, .ignore_unknown_fields = true });
        errdefer parsed.deinit();
        var caps = broker.Caps.empty;
        for (parsed.value.caps) |name| caps.insert(broker.Cap.fromName(name) orelse return error.UnknownRight);

        const g = s.find(id) orelse blk: {
            const g = try a.create(Guest);
            errdefer a.destroy(g);
            const own = try a.dupe(u8, id);
            errdefer a.free(own);
            try s.all.ensureUnusedCapacity(a, 1);
            const index = s.br.freeIndex(0) orelse return error.TooManyPlugins;
            const source = s.next_source;
            for (0..places) |k| try s.br.vessels.registerSource(source + @as(store.SourceId, @intCast(k)));
            s.next_source += places;
            g.* = .{
                .id = own,
                .grants = try std.json.parseFromSlice(Grants, a, "{}", .{}),
                .state = .{ .broker = s.br, .index = index, .id = own, .source = source, .source_span = places, .caps = caps },
            };
            errdefer g.grants.deinit();
            try s.br.registerPlugin(&g.state);
            s.all.appendAssumeCapacity(g);
            break :blk g;
        };
        // A fault says nothing about the anchor or the last place of the boat, so both are
        // there after the new start. A right that a person took away takes them along.
        const keeps = g.broke and caps.supersetOf(g.state.caps);
        s.br.dropPlugin(g.state.index, broker.wallMs(), if (keeps) .broke else .closed);
        if (g.broke) s.br.endStopped(g.state.index);
        g.broke = false;
        const v = parsed.value;
        s.br.mu.lock();
        defer s.br.mu.unlock();
        g.grants.deinit();
        g.grants = parsed;
        g.state.enabled = true;
        g.state.caps = caps;
        g.state.asked = caps;
        g.state.tcp_addrs = v.tcp;
        g.state.udp_ports = v.udp;
        g.state.http_hosts = v.http;
        g.state.ws_hosts = v.ws;
    }

    /// Ends what it has: its connections, its values, and its alarms. With `then` it had a
    /// fault: an alarm that nobody answered stays, also when it starts again, and one more
    /// says that the plugin has stopped.
    pub fn close(s: *Guests, id: []const u8, then: ?broker.Stopped) void {
        const g = s.find(id) orelse return;
        s.br.dropPlugin(g.state.index, broker.wallMs(), if (then != null) .broke else .closed);
        if (then) |what| {
            g.broke = true;
            return s.br.alarmStopped(g.state.index, g.grants.value.name, g.state.caps.contains(.alerts_raise), what);
        }
        s.br.removePlugin(&g.state);
        _ = s.all.orderedRemove(std.mem.indexOfScalar(*Guest, s.all.items, g).?);
        const a = s.br.alloc;
        g.grants.deinit();
        a.free(g.id);
        a.destroy(g);
    }

    /// One call of a guest that is open. See `natives.serve`.
    pub fn call(s: *Guests, id: []const u8, what: Serve, handle: i64, text: []const u8, more: []const u8, out: []u8) i64 {
        const g = s.find(id) orelse return -1;
        if (!g.state.enabled) return -1;
        return natives.serve(&g.state, what, handle, text, more, out);
    }

    /// The next thing that happened to a connection of any guest. It is good until the
    /// next call.
    pub fn next(s: *Guests) ?News {
        if (s.last) |e| s.br.freeEvent(e);
        s.last = null;
        for (s.all.items) |g| while (s.br.popFor(g.state.index)) |e| {
            s.last = e;
            var n: News = .{ .id = g.id, .handle = @bitCast(e.handle), .kind = .data, .data = e.payload };
            switch (e.kind) {
                broker.Kind.tcp_connected, broker.Kind.ws_open => n.kind = .opened,
                broker.Kind.tcp_data, broker.Kind.udp_data, broker.Kind.ws_data => {},
                broker.Kind.tcp_closed => n.kind = .closed,
                broker.Kind.ws_closed => {
                    n.kind = .closed;
                    n.status = number(e.payload, "\"code\":");
                },
                broker.Kind.http_response => {
                    if (e.payload.len < 4) continue;
                    const head = 4 + @as(usize, std.mem.readInt(u32, e.payload[0..4], .little));
                    if (head > e.payload.len) continue;
                    n.kind = .closed;
                    n.status = number(e.payload[4..head], "\"status\":");
                    n.data = e.payload[head..];
                },
                else => {
                    s.br.freeEvent(e);
                    s.last = null;
                    continue;
                },
            }
            return n;
        };
        return null;
    }
};

/// The number after `key`. The broker wrote this text, with the number first.
fn number(json: []const u8, key: []const u8) i32 {
    const at = (std.mem.indexOf(u8, json, key) orelse return 0) + key.len;
    var end = at;
    while (end < json.len and std.ascii.isDigit(json[end])) end += 1;
    return std.fmt.parseInt(i32, json[at..end], 10) catch 0;
}

const t = std.testing;
const ais = @import("aisstore.zig");

const Rig = struct {
    vessels: store.Store,
    ships: ais.AisStore,
    br: broker.Broker,
    source: store.SourceId = 1,
    guests: Guests,

    fn init(r: *Rig) !void {
        r.vessels = try .init(t.allocator);
        r.ships = .init(t.allocator);
        r.br = .init(t.allocator, &r.vessels, &r.ships, .{});
        r.br.setLog(null, struct {
            fn quiet(_: ?*anyopaque, _: u32, _: []const u8, _: []const u8) void {}
        }.quiet);
        r.source = 1;
        r.guests = .{ .br = &r.br };
    }
    fn deinit(r: *Rig) void {
        r.guests.deinit();
        r.br.deinit();
        r.ships.deinit();
        r.vessels.deinit();
    }
    fn call(r: *Rig, what: Serve, text: []const u8, more: []const u8) i64 {
        return r.guests.call("a", what, 0, text, more, &.{});
    }
};

test "a guest does what its rights allow, and nothing else" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    try r.guests.open("a", "{\"caps\":[\"vessel.publish\",\"net.tcp-client\"],\"tcp\":[\"ship.local\"]}");
    try t.expectEqual(@as(i64, 1), r.call(.publish, "{\"updates\":[{\"path\":\"environment.depth.belowKeel\",\"value\":4.5}]}", ""));
    try t.expectEqual(@as(f64, 4.5), r.vessels.readElected("environment.depth.belowKeel", broker.wallMs()).?.value.number);
    // Another host, a right that it has not, and a word that is no port.
    try t.expect(r.call(.tcp, "ship.local", "10110") > 0);
    try t.expectEqual(@as(i64, -1), r.call(.tcp, "elsewhere.example", "10110"));
    try t.expectEqual(@as(i64, -1), r.call(.tcp, "ship.local", "many"));
    try t.expectEqual(@as(i64, -1), r.call(.alarm, "{\"title\":\"Shallow\"}", ""));
    try t.expectEqual(@as(i64, -1), r.call(.udp, "2000", ""));
    try t.expectEqual(@as(i64, -1), r.call(.http, "{\"url\":\"https://elsewhere.example/\"}", ""));
    try t.expectEqual(@as(i64, -1), r.call(.save, "k", "v"));
    // Nobody with this ID, and a right that does not exist.
    try t.expectEqual(@as(i64, -1), r.guests.call("b", .publish, 0, "{}", "", &.{}));
    try t.expectError(error.UnknownRight, r.guests.open("b", "{\"caps\":[\"everything\"]}"));
    // Its values go with it.
    r.guests.close("a", null);
    try t.expect(r.vessels.readElected("environment.depth.belowKeel", broker.wallMs()) == null);
    try t.expectEqual(@as(i64, -1), r.call(.publish, "{\"updates\":[]}", ""));
}

test "an alarm of a guest stays when the guest had a fault, with one that says so" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const rights = "{\"name\":\"Anchor watch\",\"caps\":[\"alerts.raise\"]}";
    try r.guests.open("a", rights);
    const drags = "{\"key\":\"drags\",\"severity\":\"alarm\",\"title\":\"The anchor drags\"}";
    try t.expectEqual(@as(i64, 0), r.call(.alarm, drags, ""));
    r.guests.close("a", .again);
    try t.expectEqual(@as(usize, 2), r.br.alerts.items.len);
    try t.expectEqualStrings("Anchor watch has stopped", r.br.alerts.items[1].title);
    try t.expectEqual(@as(i64, -1), r.call(.alarm, drags, ""));
    try t.expectEqualStrings("Its alarms do not work now. It starts again by itself.", r.br.alerts.items[1].body);
    // It runs again. Nobody knows if the anchor holds, so that alarm is still there, and the
    // plugin that raises it again means the same one.
    try r.guests.open("a", rights);
    try t.expectEqual(@as(usize, 2), r.br.alerts.items.len);
    try t.expectEqual(null, r.br.alerts.items[0].ended_ms);
    try t.expect(r.br.alerts.items[1].ended_ms != null);
    try t.expectEqual(@as(i64, 0), r.call(.alarm, drags, ""));
    try t.expectEqual(@as(usize, 2), r.br.alerts.items.len);
    // A person answers that it stopped. When it stops for good, they hear it once more.
    try t.expect(r.br.ackAlert(r.br.alerts.items[1].id));
    r.guests.close("a", .by_hand);
    const last = r.br.alerts.items[r.br.alerts.items.len - 1];
    try t.expectEqualStrings("Its alarms do not work now. Start it on the page Plugins.", last.body);
    try t.expect(!last.acknowledged and last.ended_ms == null);
    // With no right to raise an alarm it has none, and the end of one that works takes all
    // of them along.
    try r.guests.open("a", "{\"name\":\"Anchor watch\",\"caps\":[]}");
    try t.expectEqual(@as(usize, 0), r.br.alerts.items.len);
    try r.guests.open("a", rights);
    try t.expectEqual(@as(i64, 0), r.call(.alarm, drags, ""));
    r.guests.close("a", null);
    try t.expectEqual(@as(usize, 0), r.br.alerts.items.len);
}

test "an alarm that was answered during a fault sounds again when the danger comes back later" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const rights = "{\"name\":\"Ships\",\"caps\":[\"alerts.raise\"]}";
    const near = "{\"key\":\"ship\",\"severity\":\"alarm\",\"title\":\"A ship is near\"}";
    try r.guests.open("a", rights);
    try t.expectEqual(@as(i64, 0), r.call(.alarm, near, ""));
    const first = r.br.alerts.items[0].id;
    // Answered while the guest is down: the new start takes it away, and the same ship sounds.
    r.guests.close("a", .again);
    try t.expect(r.br.ackAlert(first));
    try r.guests.open("a", rights);
    try t.expectEqual(@as(i64, 0), r.call(.alarm, near, ""));
    var ship = &r.br.alerts.items[r.br.alerts.items.len - 1];
    try t.expect(ship.id != first and !ship.acknowledged);
    // Answered after the new start: the same ship a moment later is still answered.
    r.guests.close("a", .again);
    try r.guests.open("a", rights);
    ship = for (r.br.alerts.items) |*a| {
        if (std.mem.eql(u8, a.key, "ship")) break a;
    } else return error.TheAlarmIsGone;
    const second = ship.id;
    try t.expect(r.br.ackAlert(second));
    try t.expectEqual(@as(i64, 0), r.call(.alarm, near, ""));
    try t.expect(ship.id == second and ship.acknowledged);
    // After the time with no news, here with no wait, the ship is a new danger.
    for (r.br.alerts.items) |*a| a.last_ms -= broker.alert_clear_ms + 1;
    try t.expectEqual(@as(i64, 0), r.call(.alarm, near, ""));
    const last = r.br.alerts.items[r.br.alerts.items.len - 1];
    try t.expectEqualStrings("A ship is near", last.title);
    try t.expect(last.id != second and !last.acknowledged and last.ended_ms == null);
}

test "a connection that the person switches off takes its place along, with no alarm" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    try r.guests.open("a", "{\"caps\":[\"vessel.publish\"]}");
    const wall = broker.wallMs();
    const g = &r.guests.all.items[0].state;
    try r.vessels.set("navigation.position", "{\"lat\":1,\"lon\":2}", wall, g.sourceAt(1));
    r.br.ageStores(0, 0, wall);
    try t.expectEqual(@as(i64, 0), r.call(.changed, "", ""));
    var s: i64 = 1;
    while (s < 60) : (s += 1) r.br.ageStores(s * 1000, s * 1000, wall + s * 1000);
    try t.expectEqual(@as(usize, 0), r.br.alerts.items.len);
    try t.expect(r.vessels.readElected("navigation.position", wall + 60_000) == null);
}

test "a guest gets all that it kept in one piece" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    try r.guests.open("a", "{\"caps\":[\"storage\"]}");
    try t.expectEqual(@as(i64, 0), r.call(.save, "k", "one"));
    try t.expectEqual(@as(i64, 0), r.call(.save, "z", "\x00"));
    var room: [64]u8 = undefined;
    try t.expectEqual(@as(i64, 22), r.guests.call("a", .load, 0, "", "", room[0..4]));
    try t.expectEqual(@as(i64, 22), r.guests.call("a", .load, 0, "", "", &room));
    try t.expectEqualStrings("\x01\x00\x00\x00\x03\x00\x00\x00kone\x01\x00\x00\x00\x01\x00\x00\x00z\x00", room[0..22]);
}

test "a guest hears of its connections in three words" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    try r.guests.open("a", "{}");
    const index = r.guests.all.items[0].state.index;
    r.br.push(index, broker.Kind.tcp_connected, 7, "");
    r.br.push(index, broker.Kind.tcp_data, 7, "$GPGGA");
    r.br.push(index, 99, 1, "");
    r.br.push(index, broker.Kind.ws_closed, 8, "{\"code\":1006,\"reason\":\"gone\"}");
    r.br.push(index, broker.Kind.http_response, 9, "\x0e\x00\x00\x00{\"status\":404}Not here");
    for ([_]News{
        .{ .id = "a", .handle = 7, .kind = .opened },
        .{ .id = "a", .handle = 7, .kind = .data, .data = "$GPGGA" },
        .{ .id = "a", .handle = 8, .kind = .closed, .status = 1006, .data = "{\"code\":1006,\"reason\":\"gone\"}" },
        .{ .id = "a", .handle = 9, .kind = .closed, .status = 404, .data = "Not here" },
    }) |want| try t.expectEqualDeep(want, r.guests.next().?);
    try t.expect(r.guests.next() == null);
}
