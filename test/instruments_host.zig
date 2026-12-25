//! The instruments of one boat behind one connection: the real nmea0183,
//! signalk and ownship modules, the real host, and one loopback gateway that
//! writes what the test tells it to.
//!
//! What it proves, which nothing else does:
//!   - two receivers behind one row do not make the boat jump. The first one
//!     holds a value until it is silent for five seconds;
//!   - a compass that knows only magnetic north turns the bow, with the
//!     variation that the GPS or the server gives;
//!   - with no variation there is no heading, and the plugin says why;
//!   - at anchor the bow does not turn with the noise of the GPS;
//!   - our own transponder, heard by a second receiver, is not a ship.
//!
//! Each value goes the whole way: bytes on a socket, the store, and the hull in
//! the overlay. The boat and its numbers are invented.

const std = @import("std");
const host = @import("host");
const overlay = @import("overlay");

const broker = host.broker;
const net = host.net;
const vstore = host.store;
const aisstore = host.aisstore;

const nmea_id = "org.beetlebug.nmea0183";
const sk_id = "org.beetlebug.signalk";
const own_id = "org.beetlebug.ownship";

const io = std.Io.Threaded.global_single_threaded.io();
const deadline_ms: i64 = 8_000;

const position_path = "navigation.position";
const heading_path = "navigation.headingTrue";

// ---------------------------------------------------------------------------
// the gateway
// ---------------------------------------------------------------------------

/// A server that takes one client and writes what the test hands it. It has no
/// loop of its own, so the test decides who talks and who is silent.
const Wire = struct {
    fd: net.Socket = net.invalid,
    peer: net.Socket = net.invalid,
    port: u16 = 0,

    fn open(self: *Wire) !void {
        self.fd = try net.listen4(&self.port);
    }

    fn accept(self: *Wire) !void {
        var fds = [_]net.pollfd{.{ .fd = self.fd, .events = net.POLL.IN, .revents = 0 }};
        if (net.poll(&fds, @intCast(deadline_ms)) == 0) return error.NobodyDialled;
        self.peer = try net.accept(self.fd);
        net.noSigPipe(self.peer);
    }

    fn close(self: *Wire) void {
        if (net.valid(self.peer)) net.close(self.peer);
        if (net.valid(self.fd)) net.close(self.fd);
        self.* = .{};
    }

    fn write(self: *Wire, data: []const u8) !void {
        var off: usize = 0;
        while (off < data.len) {
            const n = net.send(self.peer, data[off..]);
            if (n <= 0) return error.WriteFailed;
            off += @intCast(n);
        }
    }

    /// One NMEA 0183 sentence, with its checksum. The time of an RMC, 120000 in the
    /// tests, moves on: a receiver whose time stands counts as one that hangs. It has
    /// thousandths, so each sentence is a new one and a test can measure a silence.
    fn nmea(self: *Wire, comptime fmt: []const u8, args: anytype) !void {
        var body: [100]u8 = undefined;
        var timed: [104]u8 = undefined;
        var b: []const u8 = try std.fmt.bufPrint(&body, fmt, args);
        const old = "120000";
        if (std.mem.indexOf(u8, b, "RMC," ++ old ++ ",")) |rmc| {
            const at = rmc + 4;
            const ms: u64 = @intCast(broker.monoMs());
            const s = ms / 1000;
            b = try std.fmt.bufPrint(&timed, "{s}{d:0>2}{d:0>2}{d:0>2}.{d:0>3}{s}", .{ b[0..at], s / 3600 % 24, s / 60 % 60, s % 60, ms % 1000, b[at + old.len ..] });
        }
        var sum: u8 = 0;
        for (b) |c| sum ^= c;
        var line: [114]u8 = undefined;
        try self.write(try std.fmt.bufPrint(&line, "${s}*{X:0>2}\r\n", .{ b, sum }));
    }

    /// One AIS message in one sentence. VDO is our own transponder.
    fn ais(self: *Wire, kind: []const u8, payload: []const u8) !void {
        var body: [100]u8 = undefined;
        const b = try std.fmt.bufPrint(&body, "AI{s},1,1,,A,{s},0", .{ kind, payload });
        var sum: u8 = 0;
        for (b) |c| sum ^= c;
        var line: [110]u8 = undefined;
        try self.write(try std.fmt.bufPrint(&line, "!{s}*{X:0>2}\r\n", .{ b, sum }));
    }

    /// One Signal K value of the own ship.
    fn delta(self: *Wire, source: []const u8, path: []const u8, value: []const u8) !void {
        var line: [400]u8 = undefined;
        try self.write(try std.fmt.bufPrint(
            &line,
            "{{\"context\":\"vessels.self\",\"updates\":[{{\"$source\":\"{s}\",\"values\":[{{\"path\":\"{s}\",\"value\":{s}}}]}}]}}\r\n",
            .{ source, path, value },
        ));
    }
};

// ---------------------------------------------------------------------------
// the rig
// ---------------------------------------------------------------------------

const LogSink = struct {
    text: std.ArrayList(u8) = .empty,
    alloc: std.mem.Allocator,
    mu: vstore.Lock = .{},

    fn write(ctx: ?*anyopaque, level: u32, plugin: []const u8, msg: []const u8) void {
        const self: *LogSink = @ptrCast(@alignCast(ctx.?));
        self.mu.lock();
        defer self.mu.unlock();
        self.text.print(self.alloc, "{d}|{s}|{s}\n", .{ level, plugin, msg }) catch {};
    }

    fn has(self: *LogSink, needle: []const u8) bool {
        self.mu.lock();
        defer self.mu.unlock();
        return std.mem.indexOf(u8, self.text.items, needle) != null;
    }
};

const OvSink = struct {
    fn apply(ctx: ?*anyopaque, source: []const u8, json: []const u8) anyerror!void {
        const s: *overlay.Store = @ptrCast(@alignCast(ctx.?));
        return s.applyBatch(source, json);
    }
    fn remove(ctx: ?*anyopaque, source: []const u8) void {
        const s: *overlay.Store = @ptrCast(@alignCast(ctx.?));
        s.removeSource(source);
    }
};

const Kind = enum { nmea, signalk };

const Boat = struct {
    alloc: std.mem.Allocator,
    tmp: std.testing.TmpDir,
    dir_path: []u8,
    wire: Wire = .{},
    vessels: vstore.Store,
    ais: aisstore.AisStore,
    ov: overlay.Store,
    log: LogSink,
    br: broker.Broker,
    h: host.Host,

    /// The modules are loaded, and one row of `kind` is connected.
    fn start(self: *Boat, alloc: std.mem.Allocator, kind: Kind) !void {
        return self.startWith(alloc, kind, "");
    }

    /// The same, with the MMSI that the mariner wrote on the row.
    fn startWith(self: *Boat, alloc: std.mem.Allocator, kind: Kind, mmsi: []const u8) !void {
        self.alloc = alloc;
        self.wire = .{};
        self.tmp = std.testing.tmpDir(.{ .iterate = true });
        const dir = self.tmp.dir;
        try dir.writeFile(io, .{ .sub_path = own_id ++ ".wasm", .data = @embedFile("ownship_plugin_wasm") });
        try dir.writeFile(io, .{ .sub_path = own_id ++ ".manifest.json", .data = @embedFile("ownship_manifest") });
        switch (kind) {
            .nmea => {
                try dir.writeFile(io, .{ .sub_path = nmea_id ++ ".wasm", .data = @embedFile("nmea_plugin_wasm") });
                try dir.writeFile(io, .{ .sub_path = nmea_id ++ ".manifest.json", .data = @embedFile("nmea_manifest") });
            },
            .signalk => {
                try dir.writeFile(io, .{ .sub_path = sk_id ++ ".wasm", .data = @embedFile("signalk_plugin_wasm") });
                try dir.writeFile(io, .{ .sub_path = sk_id ++ ".manifest.json", .data = @embedFile("signalk_manifest") });
            },
        }
        self.dir_path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}", .{self.tmp.sub_path});
        self.vessels = try vstore.Store.init(alloc);
        self.ais = aisstore.AisStore.init(alloc);
        self.ov = overlay.Store.init(alloc);
        self.log = .{ .alloc = alloc };
        self.br = broker.Broker.init(alloc, &self.vessels, &self.ais, .{
            .ctx = &self.ov,
            .applyFn = OvSink.apply,
            .removeFn = OvSink.remove,
        });
        self.br.setLog(&self.log, LogSink.write);
        self.h = host.Host.init(alloc, &self.br, .{ .nmea_host = "" });
        try self.h.loadDir(self.dir_path);
        try std.testing.expectEqual(@as(usize, 2), self.h.count());
        try self.h.start();

        try self.wire.open();
        try self.row(kind, mmsi, true);
        try self.wire.accept();
        if (kind == .signalk) try self.wire.write("{\"name\":\"made up\",\"version\":\"2.0.0\",\"roles\":[\"master\"],\"self\":\"vessels.urn:mrn:signalk:uuid:11111111-2222-4333-8444-555555555555\"}\r\n");
    }

    /// Write the one row of the connection.
    fn row(self: *Boat, kind: Kind, mmsi: []const u8, on: bool) !void {
        var cfg: [240]u8 = undefined;
        try self.h.configSet(switch (kind) {
            .nmea => nmea_id,
            .signalk => sk_id,
        }, try std.fmt.bufPrint(
            &cfg,
            "{{\"{s}\":[{{\"id\":\"c-boat\",\"name\":\"Boat\",\"host\":\"127.0.0.1\",\"port\":{d},\"mmsi\":\"{s}\",\"enabled\":{}}}]}}",
            .{ if (kind == .nmea) "connections" else "servers", self.wire.port, mmsi, on },
        ));
    }

    /// As a person does it, with the switch of the row.
    fn switchOff(self: *Boat, kind: Kind) !void {
        try self.row(kind, "", false);
    }

    fn deinit(self: *Boat) void {
        self.h.stop();
        self.h.deinit();
        self.wire.close();
        self.br.deinit();
        self.ov.deinit();
        self.ais.deinit();
        self.vessels.deinit();
        self.log.text.deinit(self.alloc);
        self.alloc.free(self.dir_path);
        self.tmp.cleanup();
    }

    fn lat(self: *Boat) ?f64 {
        const r = self.vessels.readElected(position_path, broker.wallMs()) orelse return null;
        return if (!r.stale and r.value == .position) r.value.position.lat else null;
    }

    fn heading(self: *Boat) ?f64 {
        const r = self.vessels.readElected(heading_path, broker.wallMs()) orelse return null;
        return if (!r.stale and r.value == .number) r.value.number else null;
    }

    /// The angle of the hull on the chart, or null with no boat on it.
    fn hull(self: *Boat) ?f64 {
        self.ov.mu.lock();
        defer self.ov.mu.unlock();
        const o = self.ov.objs.get(own_id ++ "/ownship") orelse return null;
        return o.rot_deg;
    }

    /// Where the open hull of a lost position is, or null when there is none.
    fn lastPlace(self: *Boat) ?[2]f64 {
        self.ov.mu.lock();
        defer self.ov.mu.unlock();
        const o = self.ov.objs.get(own_id ++ "/last") orelse return null;
        return if (o.sym == .ownship_old and !o.ship_anchor) o.at else null;
    }

    fn shows(self: *Boat, comptime object: []const u8) bool {
        self.ov.mu.lock();
        defer self.ov.mu.unlock();
        return self.ov.objs.get(own_id ++ "/" ++ object) != null;
    }

    /// True when nothing of the boat is on the chart.
    fn gone(self: *Boat) bool {
        return !self.shows("ownship") and !self.shows("last") and !self.shows("track");
    }

    /// Wait until `is` says true, and say how long that took.
    fn waitFor(self: *Boat, comptime is: fn (*Boat) bool) !i64 {
        const from = broker.monoMs();
        while (broker.monoMs() - from < deadline_ms) : (broker.sleepMs(20)) {
            if (is(self)) return broker.monoMs() - from;
        }
        return error.TestUnexpectedResult;
    }

    /// True while the chart shows the line that says where the bow points.
    fn bowLine(self: *Boat) bool {
        self.ov.mu.lock();
        defer self.ov.mu.unlock();
        return self.ov.objs.get(own_id ++ "/hdg") != null;
    }

    fn says(self: *Boat, what: []const u8) bool {
        const p = self.h.find(own_id) orelse return false;
        return std.mem.indexOf(u8, p.status(), what) != null;
    }

    fn healthy(self: *Boat) !void {
        try must(!self.log.has("trapped"), "nothing trapped");
        try must(!self.log.has("denied"), "no grant was refused");
    }
};

fn must(cond: bool, comptime what: []const u8) !void {
    if (cond) return;
    std.debug.print("\nFAILED: {s}\n", .{what});
    return error.TestUnexpectedResult;
}

fn near(a: ?f64, b: f64) bool {
    return @abs((a orelse return false) - b) < 0.01;
}

const west_lat: f64 = 38.5;
const east_lat: f64 = 38.75;

/// A fix of one receiver, by its talker or its Signal K source.
fn fix(boat: *Boat, kind: Kind, who: enum { first, second }) !void {
    switch (kind) {
        .nmea => switch (who) {
            .first => try boat.wire.nmea("GPRMC,120000,A,3830.000,N,07628.000,W,5.0,90.0,250826,,,A", .{}),
            .second => try boat.wire.nmea("GNRMC,120000,A,3845.000,N,07628.000,W,5.0,90.0,250826,,,A", .{}),
        },
        .signalk => switch (who) {
            .first => try boat.wire.delta("gps.GP", position_path, "{\"latitude\":38.5,\"longitude\":-76.4667}"),
            .second => try boat.wire.delta("gps.GN", position_path, "{\"latitude\":38.75,\"longitude\":-76.4667}"),
        },
    }
}

/// Two receivers talk in turn. The boat stays on the first one while it talks,
/// and goes to the second one after five seconds of silence, not before.
fn twoReceivers(kind: Kind) !void {
    var boat: Boat = undefined;
    try boat.start(std.testing.allocator, kind);
    defer boat.deinit();

    try fix(&boat, kind, .first);
    var until = broker.monoMs() + deadline_ms;
    while (boat.lat() == null and broker.monoMs() < until) broker.sleepMs(10);
    try must(near(boat.lat(), west_lat), "the first receiver places the boat");

    for (0..20) |_| {
        try fix(&boat, kind, .second);
        broker.sleepMs(40);
        try must(near(boat.lat(), west_lat), "the boat stays on the first receiver after a fix of the second");
        try fix(&boat, kind, .first);
        broker.sleepMs(40);
        try must(near(boat.lat(), west_lat), "the boat stays on the first receiver");
    }

    const silent = broker.monoMs();
    until = silent + deadline_ms;
    while (!near(boat.lat(), east_lat) and broker.monoMs() < until) {
        try fix(&boat, kind, .second);
        broker.sleepMs(40);
    }
    const took = broker.monoMs() - silent;
    try must(near(boat.lat(), east_lat), "the second receiver takes over");
    try must(took >= 4_800, "it waited for five seconds of silence");
    try must(took < 6_000, "and not much longer");

    // The first one comes back, and it waits its turn as well.
    try fix(&boat, kind, .first);
    try fix(&boat, kind, .second);
    broker.sleepMs(100);
    try fix(&boat, kind, .first);
    broker.sleepMs(100);
    try must(near(boat.lat(), east_lat), "the receiver that came back does not take the boat away");
    try boat.healthy();
}

test "two receivers behind one NMEA 0183 row do not make the boat jump" {
    try twoReceivers(.nmea);
}

test "two receivers behind one Signal K row do not make the boat jump" {
    try twoReceivers(.signalk);
}

/// The last place of the boat stays on the chart as an open hull, with no line that
/// says where it points or goes. It goes with a new position, or with the connection
/// that the person switches off.
fn lostPosition(kind: Kind) !void {
    var boat: Boat = undefined;
    try boat.start(std.testing.allocator, kind);
    defer boat.deinit();
    const is = struct {
        fn boatThere(b: *Boat) bool {
            return b.shows("ownship") and !b.shows("last");
        }
        fn hollow(b: *Boat) bool {
            return b.lastPlace() != null;
        }
        fn nothing(b: *Boat) bool {
            return b.gone();
        }
    };

    broker.sleepMs(2_500);
    try must(boat.gone(), "with no position yet there is no boat and no last place");

    try fix(&boat, kind, .first);
    _ = try boat.waitFor(is.boatThere);
    // Signal K can say that the receiver has no position. NMEA goes silent.
    if (kind == .signalk) try boat.wire.delta("gps.GP", position_path, "null");
    const took = try boat.waitFor(is.hollow);
    if (kind == .nmea) try must(took > 3_000, "a short gap changes nothing");
    try must(took < 7_000, "the open hull comes when the position is old");
    try must(!boat.shows("ownship"), "and no solid boat beside it");
    for ([_]bool{ boat.shows("hdg"), boat.shows("cog"), boat.shows("cog_end") }) |line|
        try must(!line, "no line says where the boat points or goes");
    try must(near(boat.lastPlace().?[1], west_lat), "it is at the last place");
    try must(boat.says("no position"), "and the plugin says why");
    broker.sleepMs(6_000);
    try must(boat.lastPlace() != null, "it stays");

    try fix(&boat, kind, .second);
    _ = try boat.waitFor(is.boatThere);

    try boat.switchOff(kind);
    _ = try boat.waitFor(is.nothing);
    try boat.healthy();
}

test "a lost NMEA 0183 position leaves an open hull at the last place" {
    try lostPosition(.nmea);
}

test "a lost Signal K position leaves an open hull at the last place" {
    try lostPosition(.signalk);
}

/// Send until the hull has `want`, or the time is over.
fn turnsTo(boat: *Boat, want: f64, ctx: anytype, send: fn (@TypeOf(ctx), *Boat) anyerror!void) !bool {
    const until = broker.monoMs() + deadline_ms;
    while (broker.monoMs() < until) {
        try send(ctx, boat);
        broker.sleepMs(100);
        if (near(boat.hull(), want) and boat.bowLine()) return true;
    }
    return false;
}

test "a magnetic compass turns the bow, with the variation of the GPS" {
    var boat: Boat = undefined;
    try boat.start(std.testing.allocator, .nmea);
    defer boat.deinit();

    // 2.3 degrees W of 10 is over north: 357.7, not -2.3. The course is east,
    // so a hull that follows the GPS shows it.
    const Compass = struct {
        fn magnetic(_: void, b: *Boat) !void {
            try b.wire.nmea("GPRMC,120000,A,3830.000,N,07628.000,W,5.0,90.0,250826,12.3,W,A", .{});
            try b.wire.nmea("HCHDM,10.0,M", .{});
        }
        fn noOwnVariation(_: void, b: *Boat) !void {
            try b.wire.nmea("GPRMC,120000,A,3830.000,N,07628.000,W,5.0,90.0,250826,12.3,W,A", .{});
            try b.wire.nmea("HCHDG,50.0,,,,", .{});
        }
        fn gyro(_: void, b: *Boat) !void {
            try magnetic({}, b);
            try b.wire.nmea("HEHDT,200.0,T", .{});
        }
    };
    try must(try turnsTo(&boat, 357.7, {}, Compass.magnetic), "HDM and the variation of RMC turn the bow");
    try must(try turnsTo(&boat, 37.7, {}, Compass.noOwnVariation), "so does HDG with an empty variation");

    // A compass that knows true north is better, and it does not wait.
    const asked = broker.monoMs();
    try Compass.gyro({}, &boat);
    while (!near(boat.heading(), 200) and broker.monoMs() < asked + deadline_ms) broker.sleepMs(10);
    try must(broker.monoMs() - asked < 2_000, "a true heading takes over at once");
    for (0..20) |_| {
        try Compass.gyro({}, &boat);
        broker.sleepMs(40);
        try must(near(boat.heading(), 200), "and the magnetic one does not take it back");
    }
    try boat.healthy();
}

test "a magnetic compass turns the bow, with the variation of a Signal K server" {
    var boat: Boat = undefined;
    try boat.start(std.testing.allocator, .signalk);
    defer boat.deinit();
    const Server = struct {
        fn send(_: void, b: *Boat) !void {
            try fix(b, .signalk, .first);
            // pi/2 magnetic and pi/18 west: 90 - 10.
            try b.wire.delta("gps.GP", "navigation.magneticVariation", "-0.17453292519943295");
            try b.wire.delta("compass.HC", "navigation.headingMagnetic", "1.5707963267948966");
        }
    };
    try must(try turnsTo(&boat, 80, {}, Server.send), "the magnetic heading and the variation turn the bow");
    try boat.healthy();
}

test "with no variation there is no heading, and the plugin says why" {
    var boat: Boat = undefined;
    try boat.start(std.testing.allocator, .nmea);
    defer boat.deinit();
    const until = broker.monoMs() + deadline_ms;
    while (!boat.says("magnetic compass, no variation") and broker.monoMs() < until) {
        try boat.wire.nmea("GPRMC,120000,A,3830.000,N,07628.000,W,0.0,,250826,,,A", .{});
        try boat.wire.nmea("HCHDM,10.0,M", .{});
        broker.sleepMs(100);
    }
    try must(boat.says("magnetic compass, no variation"), "the plugin names what is missing");
    try must(boat.heading() == null, "a magnetic number is never published as a true one");
    try must(!boat.bowLine(), "no line claims to be the bow");
    try boat.healthy();
}

test "at anchor the bow does not turn with the noise of the GPS" {
    var boat: Boat = undefined;
    try boat.start(std.testing.allocator, .nmea);
    defer boat.deinit();

    // Under way first: the hull follows the course, as no compass is there.
    const Gps = struct {
        fn underWay(_: void, b: *Boat) !void {
            try b.wire.nmea("GPRMC,120000,A,3830.000,N,07628.000,W,5.0,140.0,250826,,,A", .{});
        }
    };
    try must(try turnsTo(&boat, 140, {}, Gps.underWay), "under way the hull follows the course");

    // Then the anchor: 0.1 to 0.3 kn, from everywhere.
    var prng = std.Random.DefaultPrng.init(35);
    const r = prng.random();
    const settle = broker.monoMs() + 1_500;
    const until = settle + 4_000;
    while (broker.monoMs() < until) {
        try boat.wire.nmea("GPRMC,120000,A,3830.000,N,07628.000,W,{d:.1},{d:.1},250826,,,A", .{
            0.1 + 0.2 * r.float(f64), 360.0 * r.float(f64),
        });
        broker.sleepMs(100);
        try must(near(boat.hull(), 140), "the hull stands still");
        if (broker.monoMs() > settle) try must(!boat.bowLine(), "no line claims to be the bow");
    }
    try must(boat.says("no heading"), "the plugin says that it has no heading");
    try boat.healthy();
}

/// Two invented vessels on MID 899, which belongs to no country.
const our_mmsi: u32 = 899000808;
const our_report = "1=IFar000lJQtlpFCD83IRht0000";
const ship_mmsi: u32 = 899000303;
const ship_report = "B=IFWsh0?6`O6V5TjPmDI3P4h000";

fn shipArrives(boat: *Boat) !void {
    const until = broker.monoMs() + deadline_ms;
    while (boat.ais.get(ship_mmsi) == null and broker.monoMs() < until) broker.sleepMs(10);
    try must(boat.ais.get(ship_mmsi) != null, "another ship is a target");
    try must(boat.ais.get(our_mmsi) == null, "our own transponder is not");
    try boat.healthy();
}

test "our own transponder does not come back as a ship from a second receiver" {
    var boat: Boat = undefined;
    try boat.start(std.testing.allocator, .nmea);
    defer boat.deinit();
    try boat.wire.ais("VDO", our_report);
    try boat.wire.ais("VDM", our_report);
    try boat.wire.ais("VDM", ship_report);
    try shipArrives(&boat);
}

test "our own transponder does not come back as a ship from a Signal K server" {
    var boat: Boat = undefined;
    try boat.start(std.testing.allocator, .signalk);
    defer boat.deinit();
    try boat.wire.delta("defaults", "", "{\"mmsi\":\"899000808\"}");
    // An echo stands where the boat was, so the boat has a place.
    try boat.wire.delta("gps.GP", "navigation.position", "{\"longitude\":-76.45,\"latitude\":38.97}");
    inline for (.{ our_mmsi, ship_mmsi }) |mmsi| {
        try boat.wire.write(std.fmt.comptimePrint("{{\"context\":\"vessels.urn:mrn:imo:mmsi:{d}\"," ++
            "\"updates\":[{{\"$source\":\"dev.AI\",\"values\":[{{\"path\":\"navigation.position\"," ++
            "\"value\":{{\"longitude\":-76.45,\"latitude\":38.97}}}}]}}]}}\r\n", .{mmsi}));
    }
    try shipArrives(&boat);
}

/// The same report 0.1 degree to the north, which is 11 km, and 100 m to the
/// north.
const our_report_far = "1=IFar000lJQtlpFFvP3IRht0000";
const our_report_near = "1=IFar000lJQtlpFCF?3IRht0000";

fn ourNumberStays(boat: *Boat) !void {
    const until = broker.monoMs() + deadline_ms;
    while (boat.ais.get(our_mmsi) == null and broker.monoMs() < until) broker.sleepMs(10);
    try must(boat.ais.get(our_mmsi) != null, "a ship with our number that is away from us is a target");
    try boat.healthy();
}

test "a ship with our number, 100 m from us, is a ship for a second receiver" {
    var boat: Boat = undefined;
    try boat.start(std.testing.allocator, .nmea);
    defer boat.deinit();
    try boat.wire.ais("VDO", our_report);
    // The echo, at our place, and then another ship.
    try boat.wire.ais("VDM", our_report);
    try boat.wire.ais("VDM", ship_report);
    try shipArrives(&boat);
    // A tender with the number of its yacht, 100 m off.
    try boat.wire.ais("VDM", our_report_near);
    try ourNumberStays(&boat);
}

test "with no report of our own, our number is a ship" {
    var boat: Boat = undefined;
    try boat.startWith(std.testing.allocator, .nmea, "899000808");
    defer boat.deinit();
    // No AIVDO and no position: nothing says that this is an echo.
    try boat.wire.ais("VDM", our_report);
    try ourNumberStays(&boat);
}

test "a real ship with our number, away from us, stays on the chart of a Signal K server" {
    var boat: Boat = undefined;
    try boat.start(std.testing.allocator, .signalk);
    defer boat.deinit();
    try boat.wire.delta("defaults", "", "{\"mmsi\":\"899000808\"}");
    try boat.wire.delta("gps.GP", "navigation.position", "{\"longitude\":-76.45,\"latitude\":38.97}");
    const there = "{{\"context\":\"vessels.urn:mrn:imo:mmsi:{d}\"," ++
        "\"updates\":[{{\"$source\":\"dev.AI\",\"values\":[{{\"path\":\"navigation.position\"," ++
        "\"value\":{{\"longitude\":-76.45,\"latitude\":{s}}}}}]}}]}}\r\n";
    // The echo at our place, and another ship.
    try boat.wire.write(std.fmt.comptimePrint(there, .{ our_mmsi, "38.97" }));
    try boat.wire.write(std.fmt.comptimePrint(there, .{ ship_mmsi, "38.97" }));
    try shipArrives(&boat);
    try boat.wire.write(std.fmt.comptimePrint(there, .{ our_mmsi, "39.07" }));
    try ourNumberStays(&boat);
}

/// The place of `our_report`, as a GPS says it.
const our_fix = "GPRMC,120000,A,3858.512,N,07628.170,W,5.2,87.0,250826,,,A";

test "our MMSI on the row hides our transponder, with no AIVDO" {
    var boat: Boat = undefined;
    try boat.startWith(std.testing.allocator, .nmea, "899 000 808");
    defer boat.deinit();
    try boat.wire.nmea(our_fix, .{});
    try boat.wire.ais("VDM", our_report);
    try boat.wire.ais("VDM", ship_report);
    try shipArrives(&boat);
    // A real ship with our number, 11 km away, stays.
    try boat.wire.ais("VDM", our_report_far);
    try ourNumberStays(&boat);
}

test "another MMSI on the row hides nobody" {
    var boat: Boat = undefined;
    try boat.startWith(std.testing.allocator, .nmea, "899000111");
    defer boat.deinit();
    try boat.wire.nmea(our_fix, .{});
    // A ship at our place with our course is a stranger, with its alarm.
    try boat.wire.ais("VDM", our_report);
    try ourNumberStays(&boat);
}

test "our MMSI on the row of a Signal K server hides our transponder" {
    var boat: Boat = undefined;
    try boat.startWith(std.testing.allocator, .signalk, "899000808");
    defer boat.deinit();
    try boat.wire.delta("gps.GP", "navigation.position", "{\"longitude\":-76.45,\"latitude\":38.97}");
    inline for (.{ our_mmsi, ship_mmsi }) |mmsi| {
        try boat.wire.write(std.fmt.comptimePrint("{{\"context\":\"vessels.urn:mrn:imo:mmsi:{d}\"," ++
            "\"updates\":[{{\"$source\":\"dev.AI\",\"values\":[{{\"path\":\"navigation.position\"," ++
            "\"value\":{{\"longitude\":-76.45,\"latitude\":38.97}}}}]}}]}}\r\n", .{mmsi}));
    }
    try shipArrives(&boat);
}

test "a Signal K server that mixes our transponder into the boat does not move it" {
    var boat: Boat = undefined;
    try boat.start(std.testing.allocator, .signalk);
    defer boat.deinit();
    const late = "{\"latitude\":38.6,\"longitude\":-76.4667}";

    // The transponder talks first. It is better than no position.
    try boat.wire.delta("radio.AI", position_path, late);
    const until = broker.monoMs() + deadline_ms;
    while (boat.lat() == null and broker.monoMs() < until) broker.sleepMs(10);
    try must(near(boat.lat(), 38.6), "the transponder places the boat while nobody else does");

    // The GPS does not wait for it, and keeps the boat.
    try fix(&boat, .signalk, .first);
    broker.sleepMs(100);
    try must(near(boat.lat(), west_lat), "the GPS takes the boat at once");
    for (0..20) |_| {
        try boat.wire.delta("radio.AI", position_path, late);
        broker.sleepMs(40);
        try must(near(boat.lat(), west_lat), "the transponder does not take it back");
        try fix(&boat, .signalk, .first);
        broker.sleepMs(40);
    }
    try boat.healthy();
}

test "a GPS that hangs and repeats its last sentence loses its position" {
    var boat: Boat = undefined;
    try boat.start(std.testing.allocator, .nmea);
    defer boat.deinit();
    // The time is not the 120000 that moves on.
    const old = "GPRMC,115959,A,3830.000,N,07628.000,W,6.0,90.0,250826,,,A";
    const from = broker.monoMs();
    var live_ms: i64 = 0;
    while (broker.monoMs() - from < 9_000) : (broker.sleepMs(200)) {
        try boat.wire.nmea(old, .{});
        const r = boat.vessels.readElected(position_path, broker.wallMs()) orelse continue;
        if (!r.stale) live_ms = broker.monoMs() - from;
    }
    try must(live_ms > 1_000, "the first sentence is a position");
    try must(live_ms < 8_000, "and the same one again is none");
    // It works again.
    const until = broker.monoMs() + deadline_ms;
    while (broker.monoMs() < until) : (broker.sleepMs(100)) {
        try boat.wire.nmea("GPRMC,120000,A,3830.000,N,07628.000,W,6.0,90.0,250826,,,A", .{});
        const r = boat.vessels.readElected(position_path, broker.wallMs()) orelse continue;
        if (!r.stale) return;
    }
    return error.TimedOut;
}

test "a GPS that hangs behind a Signal K server loses its position" {
    var boat: Boat = undefined;
    try boat.start(std.testing.allocator, .signalk);
    defer boat.deinit();
    const Gps = struct {
        fn says(b: *Boat, time: []const u8) !void {
            var line: [400]u8 = undefined;
            try b.wire.write(try std.fmt.bufPrint(&line, "{{\"context\":\"vessels.self\",\"updates\":[{{\"$source\":\"gps.GP\",\"timestamp\":\"{s}\"," ++
                "\"values\":[{{\"path\":\"navigation.position\",\"value\":{{\"latitude\":38.5,\"longitude\":-76.4667}}}}]}}]}}\r\n", .{time}));
        }
        fn live(b: *Boat) bool {
            const r = b.vessels.readElected(position_path, broker.wallMs()) orelse return false;
            return !r.stale;
        }
    };
    const from = broker.monoMs();
    var live_ms: i64 = 0;
    while (broker.monoMs() - from < 9_000) : (broker.sleepMs(200)) {
        try Gps.says(&boat, "2026-08-25T11:59:59.000Z");
        if (Gps.live(&boat)) live_ms = broker.monoMs() - from;
    }
    try must(live_ms > 1_000, "the first fix is a position");
    try must(live_ms < 8_000, "and the same one again is none");
    // It works again, at the same place.
    const until = broker.monoMs() + deadline_ms;
    var s: u32 = 0;
    while (broker.monoMs() < until) : (broker.sleepMs(200)) {
        var time: [24]u8 = undefined;
        try Gps.says(&boat, try std.fmt.bufPrint(&time, "2026-08-25T12:00:{d:0>2}.000Z", .{s % 60}));
        s += 1;
        if (Gps.live(&boat)) return;
    }
    return error.TimedOut;
}
