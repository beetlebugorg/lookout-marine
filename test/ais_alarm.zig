//! The AIS plugin's collision alarm, driven by data rather than by drawing.
//!
//! The real ais .wasm, the real host, the real stores. The test writes own
//! ship's fix into the vessel store and one closing target into the AIS store,
//! and reads back the alert the plugin raised. What it proves, which nothing
//! else does:
//!
//!   - the alarm is decided when the values arrive, so it fires with the
//!     plugin's draw timer stood down and nothing on the chart;
//!   - the gate's edge holds one approach to one alarm, however many reports
//!     arrive between the crossing and the end of the run. Evaluating on the
//!     data path runs the gate an order of magnitude more often than the draw
//!     timer did, and only the latch keeps that from being an order of
//!     magnitude more alarms;
//!   - an acknowledgement is the mariner's and the plugin cannot take it back.
//!     The words move under a live alarm, because a target sends its name after
//!     its first position report, and the alert is keyed on the vessel so all
//!     of that stays one alert;
//!   - a ship that nobody hears any more turns old on the chart and then goes, by
//!     its age, whatever took its reports away;
//!   - a ship that the speed limit hides rings and shows all the same.
//!
//! The plugin arrives as an anonymous import, like plugins/echo does for
//! host_smoke: importing host.zig must never drag a plugin binary into the
//! core.

const std = @import("std");
const host = @import("host");
const overlay = @import("overlay");

const broker = host.broker;
const vstore = host.store;
const aisstore = host.aisstore;

const ais_wasm = @embedFile("ais_plugin_wasm");
const ais_manifest = @embedFile("ais_manifest");
const ais_id = "org.beetlebug.ais";
const io = std.Io.Threaded.global_single_threaded.io();

/// How long a wait-for gives up after. Generous: the values have to cross
/// the fanout tick and the interpreter on a loaded machine.
const deadline_ms: i64 = 8_000;

/// The source the test publishes as. The plugin holds source 1; this is
/// registered after it, so nothing about priority is in question.
const test_source: vstore.SourceId = 90;

/// The invented target, on MID 899, which is unallocated: no real vessel can
/// hold it.
const target_mmsi: u32 = 899000101;

// ---------------------------------------------------------------------------
// the encounter
// ---------------------------------------------------------------------------

/// Metres per degree of latitude, the constant cpa.zig lays its plane out
/// with. The two have to agree or the designed approach is not the one the
/// plugin solves.
const m_per_deg_lat: f64 = 111132.0;

const base_lat: f64 = 38.9763;
const base_lon: f64 = -76.4767;

/// Head-on, from the first case in cpa.zig's own tests: own ship makes north
/// at 5 m/s and the target is 2000 m ahead making south at 5 m/s, 50 m off to
/// starboard. They close at 10 m/s, so the approach is 200 s away and 50 m
/// wide: well inside the shipped gate of 926 m and 600 s.
const closing_mps: f64 = 5.0;
const offset_m: f64 = 50.0;
const gap_m: f64 = 2000.0;

fn latAt(north_m: f64) f64 {
    return base_lat + north_m / m_per_deg_lat;
}

fn lonAt(east_m: f64) f64 {
    const cos_lat = @cos(base_lat * std.math.pi / 180.0);
    return base_lon + east_m / (m_per_deg_lat * cos_lat);
}

/// The second vessel, on the same unallocated MID.
const other_mmsi: u32 = 899000102;

/// Far enough ahead that the approach is 4000 s away: outside the gate's time
/// limit, so the target is drawn and is not dangerous.
const opened_m: f64 = 40_000;

/// Own ship, `metres` north of where the encounter started.
fn publishOwnShip(vessels: *vstore.Store, metres: f64) !void {
    const now = broker.wallMs();
    var buf: [96]u8 = undefined;
    try vessels.set(
        "navigation.position",
        try std.fmt.bufPrint(&buf, "{{\"lat\":{d:.7},\"lon\":{d:.7}}}", .{ latAt(metres), base_lon }),
        now,
        test_source,
    );
    var speed: [32]u8 = undefined;
    try vessels.set(
        "navigation.speedOverGround",
        try std.fmt.bufPrint(&speed, "{d}", .{closing_mps}),
        now,
        test_source,
    );
    try vessels.set("navigation.courseOverGroundTrue", "0", now, test_source);
}

/// One report from a target making south, `north_m` north of where the
/// encounter started. A null name is a target heard by position report alone,
/// which is how most of them are first heard: the static message carrying the
/// name arrives on its own schedule.
fn publishTarget(
    ais: *aisstore.AisStore,
    mmsi: u32,
    name: ?[]const u8,
    north_m: f64,
    east_m: f64,
) !void {
    try ais.upsert(.{
        .mmsi = mmsi,
        .lat = latAt(north_m),
        .lon = lonAt(east_m),
        .sog = closing_mps,
        .cog = 180,
        .heading = 180,
        .name = name,
        .ts_ms = broker.wallMs(),
    }, test_source);
}

/// Own ship and the target, both `metres` along their courses from where the
/// encounter started. Publishing the pair again with a larger `metres` is one
/// more report of the same approach.
fn publishEncounter(vessels: *vstore.Store, ais: *aisstore.AisStore, metres: f64) !void {
    try publishOwnShip(vessels, metres);
    try publishTarget(ais, target_mmsi, "SPECKLED KETTLE", gap_m - metres, offset_m);
}

// ---------------------------------------------------------------------------
// the rig
// ---------------------------------------------------------------------------

/// Keeps every broker log line. The alarm is counted here rather than in the
/// held-alert list because the host deduplicates a repeated alert: the list
/// would read 1 even if the plugin raised twenty, and the number of times the
/// plugin decided to raise is exactly what the latch is about.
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
        return self.count(needle) > 0;
    }

    fn count(self: *LogSink, needle: []const u8) usize {
        self.mu.lock();
        defer self.mu.unlock();
        var n: usize = 0;
        var rest: []const u8 = self.text.items;
        while (std.mem.indexOf(u8, rest, needle)) |i| {
            n += 1;
            rest = rest[i + needle.len ..];
        }
        return n;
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

const Rig = struct {
    alloc: std.mem.Allocator,
    tmp: std.testing.TmpDir,
    dir_path: []u8,
    vessels: *vstore.Store,
    ais: *aisstore.AisStore,
    ov: *overlay.Store,
    log: *LogSink,
    br: *broker.Broker,
    h: *host.Host,

    fn init(alloc: std.mem.Allocator) !Rig {
        var tmp = std.testing.tmpDir(.{ .iterate = true });
        errdefer tmp.cleanup();
        try tmp.dir.writeFile(io, .{ .sub_path = ais_id ++ ".wasm", .data = ais_wasm });
        try tmp.dir.writeFile(io, .{ .sub_path = ais_id ++ ".manifest.json", .data = ais_manifest });
        const dir_path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}", .{tmp.sub_path});
        errdefer alloc.free(dir_path);

        const vessels = try alloc.create(vstore.Store);
        vessels.* = try vstore.Store.init(alloc);
        const ais = try alloc.create(aisstore.AisStore);
        ais.* = aisstore.AisStore.init(alloc);
        const ov = try alloc.create(overlay.Store);
        ov.* = overlay.Store.init(alloc);
        const log = try alloc.create(LogSink);
        log.* = .{ .alloc = alloc };
        const br = try alloc.create(broker.Broker);
        br.* = broker.Broker.init(alloc, vessels, ais, .{
            .ctx = ov,
            .applyFn = OvSink.apply,
            .removeFn = OvSink.remove,
        });
        br.setLog(log, LogSink.write);
        const h = try alloc.create(host.Host);
        h.* = host.Host.init(alloc, br, .{});
        return .{
            .alloc = alloc,
            .tmp = tmp,
            .dir_path = dir_path,
            .vessels = vessels,
            .ais = ais,
            .ov = ov,
            .log = log,
            .br = br,
            .h = h,
        };
    }

    /// Load the plugin and give it its own dispatch thread, then register the
    /// source this test publishes as.
    fn start(self: *Rig) !void {
        try self.h.loadDir(self.dir_path);
        try std.testing.expectEqual(@as(usize, 1), self.h.count());
        try self.h.start();
        try self.vessels.registerSource(test_source);
    }

    fn deinit(self: *Rig) void {
        self.h.stop();
        self.h.deinit();
        self.br.deinit();
        self.ov.deinit();
        self.ais.deinit();
        self.vessels.deinit();
        self.log.text.deinit(self.alloc);
        self.alloc.destroy(self.h);
        self.alloc.destroy(self.br);
        self.alloc.destroy(self.ov);
        self.alloc.destroy(self.ais);
        self.alloc.destroy(self.vessels);
        self.alloc.destroy(self.log);
        self.alloc.free(self.dir_path);
        self.tmp.cleanup();
    }
};

fn must(cond: bool, comptime what: []const u8) !void {
    if (cond) return;
    std.debug.print("\nFAILED: {s}\n", .{what});
    return error.TestUnexpectedResult;
}

fn waitFor(ctx: anytype, ready: fn (@TypeOf(ctx)) bool) !void {
    const until = broker.monoMs() + deadline_ms;
    while (broker.monoMs() < until) {
        if (ready(ctx)) return;
        broker.sleepMs(20);
    }
    return error.TimedOut;
}

fn alarmed(log: *LogSink) bool {
    return log.has("AIS CPA alarm");
}

/// The alerts the host is holding, read back through the call the shell makes
/// and parsed. The strings point into `text`, so the two are freed together.
const Held = struct {
    alloc: std.mem.Allocator,
    text: std.ArrayList(u8),
    doc: std.json.Parsed(std.json.Value),

    fn read(alloc: std.mem.Allocator, br: *broker.Broker) !Held {
        var text: std.ArrayList(u8) = .empty;
        errdefer text.deinit(alloc);
        try br.alertsJson(&text);
        return .{
            .alloc = alloc,
            .text = text,
            .doc = try std.json.parseFromSlice(std.json.Value, alloc, text.items, .{}),
        };
    }

    fn deinit(self: *Held) void {
        self.doc.deinit();
        self.text.deinit(self.alloc);
    }

    fn list(self: *const Held) []std.json.Value {
        return self.doc.value.object.get("alerts").?.array.items;
    }

    /// One alert, in the order a shell reads them: unanswered first.
    fn at(self: *const Held, i: usize) std.json.ObjectMap {
        return self.list()[i].object;
    }
};

/// Every overlay object this plugin owns. The host namespaces an id by the
/// plugin that drew it, so the prefix is the ownership test.
fn drawnObjects(ov: *overlay.Store) usize {
    ov.mu.lock();
    defer ov.mu.unlock();
    var n: usize = 0;
    for (ov.objs.keys()) |k| {
        if (std.mem.startsWith(u8, k, ais_id ++ "/")) n += 1;
    }
    return n;
}

// ---------------------------------------------------------------------------
// the tests
// ---------------------------------------------------------------------------

test "the collision alarm fires with the draw timer stood down" {
    const alloc = std.testing.allocator;
    var rig = try Rig.init(alloc);
    defer rig.deinit();
    try rig.start();

    // Take the chart away first. The library stands the draw timer down, so
    // nothing this plugin decides from here on can have been decided inside a
    // draw call.
    try rig.h.grantSet(ais_id, "overlay.draw", false);
    const p = rig.h.find(ais_id) orelse return error.PluginNotLoaded;
    try waitFor(p, struct {
        fn ready(s: *broker.Plugin) bool {
            return std.mem.indexOf(u8, s.status(), "not drawing") != null;
        }
    }.ready);

    // One vessel, closing.
    try publishEncounter(rig.vessels, rig.ais, 0);
    try waitFor(rig.log, alarmed);

    // The alert is the one the mariner would hear, named by the vessel.
    var alerts: std.ArrayList(u8) = .empty;
    defer alerts.deinit(alloc);
    try rig.br.alertsJson(&alerts);
    try must(std.mem.indexOf(u8, alerts.items, "\"AIS CPA alarm\"") != null, "the host holds the alarm");
    try must(std.mem.indexOf(u8, alerts.items, "SPECKLED KETTLE") != null, "the alarm names the vessel");

    // And nothing was drawn to decide it with. The chart is empty because the
    // mariner emptied it, and the plugin says so rather than looking broken.
    try must(drawnObjects(rig.ov) == 0, "nothing reached the chart");
    try must(p.denied == 0, "no overlay call was made, so none was refused");
    try must(!rig.log.has("trapped"), "nothing trapped");
}

// ACKNOWLEDGEMENT IS THE MARINER'S DECISION, AND NOTHING THE PLUGIN SAYS NEXT
// TAKES IT BACK. The words move under a live alarm: a target is first heard by
// position report and sends its name later, and the closing figures move with
// every report. The key is the vessel, so all of that is one alert.
test "acknowledging the alarm holds while the words move, and the next vessel still alarms" {
    const alloc = std.testing.allocator;
    var rig = try Rig.init(alloc);
    defer rig.deinit();
    try rig.start();
    const p = rig.h.find(ais_id) orelse return error.PluginNotLoaded;

    // Heard by position report alone, so the alarm can only name the MMSI.
    try publishOwnShip(rig.vessels, 0);
    try publishTarget(rig.ais, target_mmsi, null, gap_m, offset_m);
    try waitFor(rig.log, alarmed);

    var silenced: u64 = 0;
    {
        var held = try Held.read(alloc, rig.br);
        defer held.deinit();
        try must(held.list().len == 1, "one alarm is up");
        silenced = @intCast(held.at(0).get("id").?.integer);
    }
    try must(rig.br.ackAlert(silenced), "the mariner silences it");

    // The vessel opens, which re-arms the gate. The plugin says so on the
    // status line, which is how the test knows the report was answered.
    try publishOwnShip(rig.vessels, 0);
    try publishTarget(rig.ais, target_mmsi, null, opened_m, offset_m);
    try waitFor(p, struct {
        fn ready(s: *broker.Plugin) bool {
            return std.mem.indexOf(u8, s.status(), "1 targets, 0 in CPA alarm") != null;
        }
    }.ready);

    // It closes again, nearer than before and carrying the name it has since
    // sent. New words, the same danger, and the same vessel.
    try publishOwnShip(rig.vessels, 0);
    try publishTarget(rig.ais, target_mmsi, "SPECKLED KETTLE", gap_m / 2, offset_m);
    try waitFor(rig.log, struct {
        fn ready(l: *LogSink) bool {
            return l.count("AIS CPA alarm") >= 2;
        }
    }.ready);
    {
        var held = try Held.read(alloc, rig.br);
        defer held.deinit();
        try must(held.list().len == 1, "the second raise did not stack a second alert");
        try must(held.at(0).get("acknowledged").?.bool, "the acknowledgement held");
        try must(
            std.mem.indexOf(u8, held.at(0).get("body").?.string, "SPECKLED KETTLE") != null,
            "the alert names the vessel now that the name has arrived",
        );
    }

    // A DIFFERENT VESSEL IS A DIFFERENT DANGER, and nobody has seen this one.
    try publishOwnShip(rig.vessels, 0);
    try publishTarget(rig.ais, other_mmsi, "GALLEON", gap_m / 2, -offset_m);
    try waitFor(rig.log, struct {
        fn ready(l: *LogSink) bool {
            return l.count("AIS CPA alarm") >= 3;
        }
    }.ready);
    {
        var held = try Held.read(alloc, rig.br);
        defer held.deinit();
        try must(held.list().len == 2, "the second vessel raised its own alarm");
        try must(!held.at(0).get("acknowledged").?.bool, "and nobody has answered it");
        try must(
            std.mem.indexOf(u8, held.at(0).get("body").?.string, "GALLEON") != null,
            "the unanswered alarm names the vessel nobody has seen",
        );
    }
    try must(!rig.log.has("trapped"), "nothing trapped");
}

/// Answers each alarm that is up, and gives the id of the newest.
fn answerAll(rig: *Rig) !u64 {
    var held = try Held.read(std.testing.allocator, rig.br);
    defer held.deinit();
    var newest: u64 = 0;
    for (0..held.list().len) |i| {
        const id: u64 = @intCast(held.at(i).get("id").?.integer);
        newest = @max(newest, id);
        if (held.at(i).get("acknowledged").?.bool) continue;
        try must(rig.br.ackAlert(id), "the mariner answers it");
    }
    return newest;
}

/// Waits until the ship on the chart has the symbol `want`.
fn waitForLook(rig: *Rig, mmsi: u32, comptime want: overlay.Sym) !void {
    var name: [64]u8 = undefined;
    const id = try std.fmt.bufPrint(&name, ais_id ++ "/t{d}", .{mmsi});
    const until = broker.monoMs() + deadline_ms;
    while (broker.monoMs() < until) : (broker.sleepMs(20)) {
        rig.ov.mu.lock();
        defer rig.ov.mu.unlock();
        if (rig.ov.objs.get(id)) |o| if (o.sym == want) return;
    }
    return error.TimedOut;
}

fn waitForSafe(rig: *Rig, mmsi: u32) !void {
    const until = broker.monoMs() + deadline_ms;
    while (broker.monoMs() < until) : (broker.sleepMs(20)) {
        if (colorOf(rig.ov, mmsi)) |c| if (c != .target_danger) return;
    }
    return error.TimedOut;
}

test "two that swing at the edge of the limit keep the alarm that was answered" {
    const alloc = std.testing.allocator;
    var rig = try Rig.init(alloc);
    defer rig.deinit();
    try rig.start();
    try publishEncounter(rig.vessels, rig.ais, 0);
    try waitFor(rig.log, alarmed);
    const first = try answerAll(&rig);

    // One report says that it is past, and the next one that it is not.
    try publishTarget(rig.ais, target_mmsi, "SPECKLED KETTLE", -3_000, offset_m);
    try waitForSafe(&rig, target_mmsi);
    broker.sleepMs(1_500);
    try publishEncounter(rig.vessels, rig.ais, 0);
    try waitForColor(&rig, target_mmsi, .target_danger);
    broker.sleepMs(500);

    var held = try Held.read(alloc, rig.br);
    defer held.deinit();
    try must(held.list().len == 1, "one alarm is up");
    try must(held.at(0).get("id").?.integer == first, "it is the same one");
    try must(held.at(0).get("acknowledged").?.bool, "and its answer holds");
}

// One test for both, as each needs the 30 seconds of `cpa.over_after_ms`.
test "two that passed end the alarm, a silent ship does not, and the next approach sounds at once" {
    const alloc = std.testing.allocator;
    var rig = try Rig.init(alloc);
    defer rig.deinit();
    try rig.start();

    // The first ship alarms, goes far to the side, and falls silent.
    try publishOwnShip(rig.vessels, 0);
    try publishTarget(rig.ais, other_mmsi, "TANGERINE OTTER", gap_m, offset_m);
    try waitFor(rig.log, alarmed);
    const silent = try answerAll(&rig);
    try publishTarget(rig.ais, other_mmsi, "TANGERINE OTTER", gap_m, 6_000);
    try waitForSafe(&rig, other_mmsi);
    const last = rig.ais.get(other_mmsi).?;
    try rig.ais.upsert(.{ .mmsi = other_mmsi, .lat = last.lat, .lon = last.lon, .ts_ms = broker.wallMs() - 90_000 }, test_source);
    try waitForLook(&rig, other_mmsi, .target_old);

    // The second one alarms.
    try publishEncounter(rig.vessels, rig.ais, 0);
    try waitForColor(&rig, target_mmsi, .target_danger);
    broker.sleepMs(500);
    const first = try answerAll(&rig);
    try must(first != silent, "it has an alarm of its own");

    // Own ship passes both. Nobody knows where the silent one is.
    const there = gap_m + 1_000;
    const from = broker.monoMs();
    var ended_ms: i64 = 0;
    while (ended_ms == 0) {
        try publishOwnShip(rig.vessels, there);
        try publishTarget(rig.ais, target_mmsi, "SPECKLED KETTLE", there - 3_000, offset_m);
        broker.sleepMs(1_000);
        var held = try Held.read(alloc, rig.br);
        defer held.deinit();
        if (held.list().len < 2) ended_ms = broker.monoMs() - from;
        if (broker.monoMs() - from > 45_000) return error.TimedOut;
    }
    try must(ended_ms > 29_000, "it waited until that was sure");
    broker.sleepMs(3_000);
    {
        var held = try Held.read(alloc, rig.br);
        defer held.deinit();
        try must(held.list().len == 1, "one alarm is left");
        try must(held.at(0).get("id").?.integer == silent, "it is the one of the silent ship");
    }

    // The second one comes back at once, inside the two minutes of an answer.
    try publishOwnShip(rig.vessels, there);
    try publishTarget(rig.ais, target_mmsi, "SPECKLED KETTLE", there + gap_m, offset_m);
    try waitForColor(&rig, target_mmsi, .target_danger);
    broker.sleepMs(500);
    var held = try Held.read(alloc, rig.br);
    defer held.deinit();
    try must(held.list().len == 2, "there is a new alarm");
    for (0..2) |i| {
        const id = held.at(i).get("id").?.integer;
        if (id == silent) continue;
        try must(id != first, "it is a new one");
        try must(!held.at(i).get("acknowledged").?.bool, "and nobody has answered it");
    }
    try must(!rig.log.has("denied"), "nothing was refused");
}

// Two ships in one test, as each needs the 30 seconds of `cpa.over_after_ms`, and a
// third one that is held to the same time.
test "a ship that keeps well clear for 30 seconds sounds when it turns back, and one at the edge does not" {
    const alloc = std.testing.allocator;
    var rig = try Rig.init(alloc);
    defer rig.deinit();
    try rig.start();
    const silent_mmsi: u32 = 899000103;
    const report = struct {
        /// The first ship, the one at the edge, and the one with no course.
        fn publish(r: *Rig, wide: ?f64, edge_m: f64, silent_m: f64) !void {
            try publishOwnShip(r.vessels, 0);
            if (wide) |east_m| try publishTarget(r.ais, target_mmsi, "SPECKLED KETTLE", gap_m, east_m);
            try publishTarget(r.ais, other_mmsi, "TANGERINE OTTER", gap_m, edge_m);
            try r.ais.upsert(.{ .mmsi = silent_mmsi, .lat = latAt(0), .lon = lonAt(silent_m), .sog = closing_mps, .ts_ms = broker.wallMs() }, test_source);
        }
    }.publish;
    const shipOf = struct {
        fn id(held: *const Held, name: []const u8) ?struct { i64, bool } {
            for (0..held.list().len) |i| {
                const a = held.at(i);
                if (std.mem.indexOf(u8, a.get("body").?.string, name) == null) continue;
                return .{ a.get("id").?.integer, a.get("acknowledged").?.bool };
            }
            return null;
        }
    }.id;

    try report(&rig, offset_m, offset_m, 60);
    for ([_]u32{ target_mmsi, other_mmsi, silent_mmsi }) |m| try waitForColor(&rig, m, .target_danger);
    broker.sleepMs(500);
    _ = try answerAll(&rig);
    var before = try Held.read(alloc, rig.br);
    defer before.deinit();
    const edge = shipOf(&before, "TANGERINE OTTER") orelse return error.NoAlarm;
    const first = shipOf(&before, "SPECKLED KETTLE") orelse return error.NoAlarm;

    // A fourth one comes inside the limit, and nobody answers its alarm. A fifth one
    // turns away before.
    const inside_mmsi: u32 = 899000104;
    const turns_mmsi: u32 = 899000105;
    try publishTarget(rig.ais, inside_mmsi, "PURPLE HERON", 300, offset_m);
    try publishTarget(rig.ais, turns_mmsi, "WOODEN SPOON", gap_m, offset_m);
    for ([_]u32{ inside_mmsi, turns_mmsi }) |m| try waitForColor(&rig, m, .target_danger);
    broker.sleepMs(500);

    // All three still come nearer, or may do so. The first will pass 6 km off, the
    // second 1,000 m, which is outside of the limit of 926 m by less than a quarter.
    const from = broker.monoMs();
    while (broker.monoMs() - from < 34_000) : (broker.sleepMs(1_000)) {
        try report(&rig, 6_000, 1_000, 3_000);
        try publishTarget(rig.ais, inside_mmsi, "PURPLE HERON", gap_m, 6_000);
        try publishTarget(rig.ais, turns_mmsi, "WOODEN SPOON", gap_m, 6_000);
    }
    {
        var held = try Held.read(alloc, rig.br);
        defer held.deinit();
        try must(shipOf(&held, "SPECKLED KETTLE") == null, "the danger of the first is over");
        try must(held.list().len == 3, "and so is that of the ship with no course");
        // The two that nobody answered stay, and say how near each one came.
        var seen: usize = 0;
        for (0..3) |i| {
            const a = held.at(i);
            const body = a.get("body").?.string;
            const over = a.get("ended").?.integer != 0;
            if (!over) continue;
            seen += 1;
            if (std.mem.startsWith(u8, body, "PURPLE HERON"))
                try must(std.mem.endsWith(u8, body, "came inside your CPA limit"), "the fourth came inside")
            else
                try must(std.mem.endsWith(u8, body, "is closing inside your CPA limit"), "the fifth did not");
        }
        try must(seen == 2, "two dangers are over");
        _ = try answerAll(&rig);
    }

    // Each of them turns back, inside the two minutes of an answer.
    try report(&rig, offset_m, offset_m, 60);
    for ([_]u32{ target_mmsi, other_mmsi, silent_mmsi }) |m| try waitForColor(&rig, m, .target_danger);
    broker.sleepMs(500);
    var held = try Held.read(alloc, rig.br);
    defer held.deinit();
    try must(held.list().len == 3, "all three have an alarm");
    const again = shipOf(&held, "SPECKLED KETTLE") orelse return error.NoAlarm;
    try must(again[0] != first[0] and !again[1], "the first one sounds again");
    const still = shipOf(&held, "TANGERINE OTTER") orelse return error.NoAlarm;
    try must(still[0] == edge[0] and still[1], "the one at the edge keeps its answer");
}

test "one approach is one alarm, however many reports arrive" {
    const alloc = std.testing.allocator;
    var rig = try Rig.init(alloc);
    defer rig.deinit();
    try rig.start();

    // Sixty reports of the same approach, a metre and a half apart, faster
    // than the fanout will coalesce them. The gate is crossed on the first and
    // is still crossed on the last.
    try publishEncounter(rig.vessels, rig.ais, 0);
    try waitFor(rig.log, alarmed);
    for (1..60) |i| {
        try publishEncounter(rig.vessels, rig.ais, @as(f64, @floatFromInt(i)) * 1.5);
        broker.sleepMs(20);
    }
    // Long enough for every batch to have been fanned out and answered.
    broker.sleepMs(500);

    // ONE raise, not one per report. The alarm re-arms only when the target
    // leaves the gate, and it never left.
    try std.testing.expectEqual(@as(usize, 1), rig.log.count("AIS CPA alarm"));

    // The chart agrees with the alarm: the target is drawn in the danger
    // colour, from the same ruling the alarm was raised on.
    try waitFor(rig.ov, struct {
        fn ready(ov: *overlay.Store) bool {
            const o = ov.objs.get(ais_id ++ "/t899000101") orelse return false;
            return o.token == .target_danger;
        }
    }.ready);
    try must(!rig.log.has("trapped"), "nothing trapped");
    try must(!rig.log.has("denied"), "no grant was refused");
}

/// Reports `mmsi` once with the speed `sog`, heard `age_ms` ago, and waits until the
/// chart has it with the symbol `want`. The two lines of a ship go with the old look.
fn expectLook(rig: *Rig, mmsi: u32, sog: f64, age_ms: i64, comptime want: overlay.Sym) !void {
    try rig.ais.upsert(.{
        .mmsi = mmsi,
        .lat = latAt(500),
        .lon = lonAt(500),
        .sog = sog,
        .cog = 90,
        .heading = 90,
        .ts_ms = broker.wallMs() - age_ms,
    }, test_source);
    var name: [64]u8 = undefined;
    const id = try std.fmt.bufPrint(&name, ais_id ++ "/t{d}", .{mmsi});
    const until = broker.monoMs() + deadline_ms;
    while (broker.monoMs() < until) : (broker.sleepMs(20)) {
        rig.ov.mu.lock();
        defer rig.ov.mu.unlock();
        const o = rig.ov.objs.get(id) orelse continue;
        if (o.sym != want) continue;
        var line: [72]u8 = undefined;
        const lines = rig.ov.objs.contains(try std.fmt.bufPrint(&line, "{s}/hdg", .{id}));
        if (lines == (want == .target)) return;
    }
    std.debug.print("\n{s} never had the symbol {s}\n", .{ id, @tagName(want) });
    return error.TestUnexpectedResult;
}

test "a ship that nobody hears looks old by its age, and then it goes" {
    var rig = try Rig.init(std.testing.allocator);
    defer rig.deinit();
    try rig.start();

    // One report a second before the limit, and then silence. No other report wakes
    // the plugin, so the chart changes by the age alone.
    try expectLook(&rig, target_mmsi, 5, 58_000, .target);
    try waitFor(rig.ov, struct {
        fn ready(ov: *overlay.Store) bool {
            ov.mu.lock();
            defer ov.mu.unlock();
            const o = ov.objs.get(ais_id ++ "/t899000101") orelse return false;
            return o.sym == .target_old;
        }
    }.ready);
    // A new report makes it fresh again. A name alone does not.
    try expectLook(&rig, target_mmsi, 5, 0, .target);
    try expectLook(&rig, target_mmsi, 5, 70_000, .target_old);
    try rig.ais.upsert(.{ .mmsi = target_mmsi, .name = "SPECKLED KETTLE", .ts_ms = broker.wallMs() }, test_source);
    broker.sleepMs(1_500);
    try waitFor(rig.ov, struct {
        fn ready(ov: *overlay.Store) bool {
            ov.mu.lock();
            defer ov.mu.unlock();
            return ov.objs.get(ais_id ++ "/t899000101").?.sym == .target_old;
        }
    }.ready);

    // At anchor it reports each three minutes, so it is fresh at 200 s and old at 400 s.
    try expectLook(&rig, other_mmsi, 0, 200_000, .target);
    try expectLook(&rig, other_mmsi, 0, 400_000, .target_old);

    // Past its last limit a ship leaves the chart, and the other one stays.
    try rig.ais.upsert(.{ .mmsi = target_mmsi, .lat = latAt(0), .lon = lonAt(0), .sog = 5, .ts_ms = broker.wallMs() - 179_000 }, test_source);
    try waitFor(rig.ov, struct {
        fn ready(ov: *overlay.Store) bool {
            ov.mu.lock();
            defer ov.mu.unlock();
            return !ov.objs.contains(ais_id ++ "/t899000101") and ov.objs.contains(ais_id ++ "/t899000102");
        }
    }.ready);
    try must(!rig.log.has("trapped"), "nothing trapped");
}

test "a ship in the danger gate stays red when it falls silent" {
    var rig = try Rig.init(std.testing.allocator);
    defer rig.deinit();
    try rig.start();
    try publishEncounter(rig.vessels, rig.ais, 0);
    try waitFor(rig.log, alarmed);

    // Its last report becomes old, and own ship is past it. By the numbers alone the
    // danger is past.
    const last = rig.ais.get(target_mmsi).?;
    try rig.ais.upsert(.{ .mmsi = target_mmsi, .lat = last.lat, .lon = last.lon, .ts_ms = broker.wallMs() - 90_000 }, test_source);
    try waitFor(rig.ov, isOldAndRed);
    try publishOwnShip(rig.vessels, gap_m + 1_000);
    broker.sleepMs(2_500);
    try waitFor(rig.ov, isOldAndRed);
    try must(picksHave(rig.ov, "unknown, as its last report is old"), "nobody knows how close an old ship passes");
    try must(!picksHave(rig.ov, "moves away"), "a red ship never moves away");
    try std.testing.expectEqual(@as(usize, 1), rig.log.count("AIS CPA alarm"));
}

test "a ship with a course and no speed has no numbers" {
    var rig = try Rig.init(std.testing.allocator);
    defer rig.deinit();
    try rig.start();
    // It is 3 km to the east and points away. As one that lies still it would pass at 3 km.
    try publishOwnShip(rig.vessels, 0);
    try rig.ais.upsert(.{ .mmsi = target_mmsi, .lat = latAt(1_000), .lon = lonAt(3_000), .cog = 90, .ts_ms = broker.wallMs() }, test_source);
    try waitForColor(&rig, target_mmsi, .target);
    try waitFor(rig.ov, struct {
        fn says(ov: *overlay.Store) bool {
            return picksHave(ov, "unknown, as it sends no speed");
        }
    }.says);
    try must(!picksHave(rig.ov, "TCPA"), "a time that nobody can work out");
}

test "with no own course no distance is made up, and an alarm that rings stays" {
    var rig = try Rig.init(std.testing.allocator);
    defer rig.deinit();
    try rig.start();
    const p = rig.h.find(ais_id) orelse return error.PluginNotLoaded;
    const Own = struct {
        /// Own ship at the base with 5 m/s, and no course.
        fn publish(v: *vstore.Store) !void {
            const now = broker.wallMs();
            var buf: [96]u8 = undefined;
            try v.set("navigation.position", try std.fmt.bufPrint(&buf, "{{\"lat\":{d:.7},\"lon\":{d:.7}}}", .{ latAt(0), base_lon }), now, test_source);
            try v.set("navigation.speedOverGround", "5", now, test_source);
        }
        fn says(s: *broker.Plugin) bool {
            return std.mem.indexOf(u8, s.status(), "No own course: no collision alarm") != null;
        }
    };

    // A ship lies 1000 m north of a boat that moves. Counted with a course of north
    // it rings, and nobody knows whether the boat goes there.
    try Own.publish(rig.vessels);
    try rig.ais.upsert(.{ .mmsi = other_mmsi, .lat = latAt(1_000), .lon = lonAt(0), .sog = 0, .cog = 0, .ts_ms = broker.wallMs() }, test_source);
    try waitForColor(&rig, other_mmsi, .target);
    try waitFor(p, Own.says);
    try must(!alarmed(rig.log), "no alarm from a course that nobody sent");

    // The course comes, and it is north. A ship 1000 m north of us moves too and
    // sends no course: no alarm for it, and its words say why.
    try rig.ais.upsert(.{ .mmsi = target_mmsi, .lat = latAt(1_000), .lon = lonAt(50), .sog = closing_mps, .ts_ms = broker.wallMs() }, test_source);
    try publishOwnShip(rig.vessels, 0);
    try waitFor(rig.log, alarmed);
    try waitForColor(&rig, other_mmsi, .target_danger);
    try waitForColor(&rig, target_mmsi, .target);
    try must(picksHave(rig.ov, "unknown, as it sends no course"), "the ship says why it has no distance");
    try must(!picksHave(rig.ov, "moves away"), "a ship with no course never moves away");

    // The compass of the receiver fails for longer than its window of 10 s. The ship
    // stays red, and it rings no second time when the course is back.
    var i: usize = 0;
    while (i < 12) : (i += 1) {
        try Own.publish(rig.vessels);
        broker.sleepMs(1_000);
    }
    try waitFor(p, Own.says);
    try waitForColor(&rig, other_mmsi, .target_danger);
    try publishOwnShip(rig.vessels, 0);
    broker.sleepMs(1_500);
    try waitForColor(&rig, other_mmsi, .target_danger);
    try std.testing.expectEqual(@as(usize, 1), rig.log.count("AIS CPA alarm"));
}

/// True when a word of any object that a person can tap has TEXT.
fn picksHave(ov: *overlay.Store, text: []const u8) bool {
    ov.mu.lock();
    defer ov.mu.unlock();
    for (ov.objs.values()) |o| {
        if (std.mem.indexOf(u8, o.pick, text) != null) return true;
    }
    return false;
}

test "a ship that sailed away and then comes near with no course rings" {
    var rig = try Rig.init(std.testing.allocator);
    defer rig.deinit();
    try rig.start();
    // It is 3 km off to the east and goes east.
    try publishOwnShip(rig.vessels, 0);
    try rig.ais.upsert(.{ .mmsi = target_mmsi, .lat = latAt(0), .lon = lonAt(3_000), .sog = closing_mps, .cog = 90, .ts_ms = broker.wallMs() }, test_source);
    try waitForColor(&rig, target_mmsi, .target);
    // It is 800 m off and does not say where it goes. The old course would say: away.
    try publishOwnShip(rig.vessels, 0);
    try rig.ais.upsert(.{ .mmsi = target_mmsi, .lat = latAt(0), .lon = lonAt(800), .sog = closing_mps, .no_cog = true, .no_heading = true, .ts_ms = broker.wallMs() }, test_source);
    try waitFor(rig.log, alarmed);
}

test "a ship that stops to send its speed rings by the way it makes" {
    var rig = try Rig.init(std.testing.allocator);
    defer rig.deinit();
    try rig.start();
    // From Iris: a ship ahead goes away, faster than the boat behind it.
    var ship: aisstore.Update = .{ .mmsi = target_mmsi, .lat = latAt(700), .lon = base_lon, .sog = 2 * closing_mps, .cog = 0, .heading = 0, .ts_ms = broker.wallMs() - 100_000 };
    try publishOwnShip(rig.vessels, 0);
    try rig.ais.upsert(ship, test_source);
    try waitForColor(&rig, target_mmsi, .target);
    // Then it sends no speed, and makes 10 m in each ten seconds.
    ship.sog = null;
    ship.no_sog = true;
    for (1..11) |i| {
        ship.lat = latAt(700 + 10 * @as(f64, @floatFromInt(i)));
        ship.ts_ms += 10_000;
        try rig.ais.upsert(ship, test_source);
    }
    try publishOwnShip(rig.vessels, 0);
    try waitFor(rig.log, alarmed);
}

test "a ship with no speed and no course that stood for ten minutes and then comes rings" {
    var rig = try Rig.init(std.testing.allocator);
    defer rig.deinit();
    try rig.start();
    // From Iris. The boat lies still, and the ship 900 m from it begins to move.
    var place: [96]u8 = undefined;
    const at = try std.fmt.bufPrint(&place, "{{\"lat\":{d:.7},\"lon\":{d:.7}}}", .{ latAt(0), base_lon });
    try rig.vessels.set("navigation.position", at, broker.wallMs(), test_source);
    var ship: aisstore.Update = .{ .mmsi = target_mmsi, .lat = latAt(900), .lon = base_lon, .no_sog = true, .no_cog = true, .no_heading = true, .ts_ms = broker.wallMs() - 620_000 };
    for (0..61) |_| {
        try rig.ais.upsert(ship, test_source);
        ship.ts_ms += 10_000;
    }
    try waitForColor(&rig, target_mmsi, .target);
    try std.testing.expect(!alarmed(rig.log));
    ship.lat = latAt(870);
    try rig.ais.upsert(ship, test_source);
    try rig.vessels.set("navigation.position", at, broker.wallMs(), test_source);
    try waitFor(rig.log, alarmed);
}

test "a ship that never sent more than its place rings when it comes at a boat that lies still" {
    var rig = try Rig.init(std.testing.allocator);
    defer rig.deinit();
    try rig.start();
    // From Paige, lookout-marine#150: from 2000 m to the north, straight at the boat with
    // 6 m/s. Nobody knows its course, so it rings when it is inside the limit. Another
    // one lies 80 m from the boat, at anchor, and must be silent.
    var place: [96]u8 = undefined;
    const at = try std.fmt.bufPrint(&place, "{{\"lat\":{d:.7},\"lon\":{d:.7}}}", .{ latAt(0), base_lon });
    try rig.vessels.set("navigation.position", at, broker.wallMs(), test_source);
    const first = broker.wallMs() - 210_000;
    for (0..21) |i| {
        const ms = first + 10_000 * @as(i64, @intCast(i));
        try rig.ais.upsert(.{ .mmsi = other_mmsi, .lat = latAt(80), .lon = base_lon, .ts_ms = ms }, test_source);
        if (i > 10) continue;
        const m = 2_000 - 60 * @as(f64, @floatFromInt(i));
        try rig.ais.upsert(.{ .mmsi = target_mmsi, .lat = latAt(m), .lon = base_lon, .ts_ms = ms }, test_source);
    }
    try waitForColor(&rig, other_mmsi, .target);
    try waitForColor(&rig, target_mmsi, .target);
    try must(!alarmed(rig.log), "at 1400 m, and at anchor, it is silent");
    for (0..10) |i| {
        const m = 1_340 - 60 * @as(f64, @floatFromInt(i));
        try rig.ais.upsert(.{ .mmsi = target_mmsi, .lat = latAt(m), .lon = base_lon, .ts_ms = first + 110_000 + 10_000 * @as(i64, @intCast(i)) }, test_source);
    }
    try rig.vessels.set("navigation.position", at, broker.wallMs(), test_source);
    try waitFor(rig.log, alarmed);
    try waitForColor(&rig, target_mmsi, .target_danger);
    try waitForColor(&rig, other_mmsi, .target);
    try std.testing.expectEqual(@as(usize, 1), rig.log.count("AIS CPA alarm"));
}

test "a ship with no speed that comes with 0.3 m/s rings before it is there" {
    var rig = try Rig.init(std.testing.allocator);
    defer rig.deinit();
    try rig.start();
    // From Iris. The boat lies still, and the ship is 120 m from it.
    var place: [96]u8 = undefined;
    const at = try std.fmt.bufPrint(&place, "{{\"lat\":{d:.7},\"lon\":{d:.7}}}", .{ latAt(0), base_lon });
    try rig.vessels.set("navigation.position", at, broker.wallMs(), test_source);
    for (0..12) |i| {
        const m: f64 = @floatFromInt(120 - 3 * i);
        try rig.ais.upsert(.{ .mmsi = target_mmsi, .lat = latAt(m), .lon = base_lon, .cog = 180, .no_sog = true, .ts_ms = broker.wallMs() - 110_000 + 10_000 * @as(i64, @intCast(i)) }, test_source);
    }
    try waitFor(rig.log, alarmed);
}

test "a ship with no course rings inside the limit, and is over when it is clear" {
    var rig = try Rig.init(std.testing.allocator);
    defer rig.deinit();
    try rig.start();
    const report = struct {
        fn publish(r: *Rig, sog: f64, east_m: f64) !void {
            try r.ais.upsert(.{ .mmsi = target_mmsi, .lat = latAt(0), .lon = lonAt(east_m), .sog = sog, .ts_ms = broker.wallMs() }, test_source);
        }
    }.publish;
    // It moves 3 km off, and nobody knows where to.
    try publishOwnShip(rig.vessels, 0);
    try report(&rig, closing_mps, 3_000);
    try waitForColor(&rig, target_mmsi, .target);
    try must(!alarmed(rig.log), "no alarm far off");
    // It is 60 m off. Its nearest point is that or less.
    try publishOwnShip(rig.vessels, 0);
    try report(&rig, closing_mps, 60);
    try waitFor(rig.log, alarmed);
    try waitForColor(&rig, target_mmsi, .target_danger);
    try must(rig.log.has("sends no course"), "the alarm says what is known");
    // Clear of us, it is no danger that anybody knows of.
    try publishOwnShip(rig.vessels, 0);
    try report(&rig, closing_mps, 3_000);
    try waitForColor(&rig, target_mmsi, .target);
    try std.testing.expectEqual(@as(usize, 1), rig.log.count("AIS CPA alarm"));
}

fn isOldAndRed(ov: *overlay.Store) bool {
    ov.mu.lock();
    defer ov.mu.unlock();
    const o = ov.objs.get(ais_id ++ "/t899000101") orelse return false;
    return o.sym == .target_old and o.token == .target_danger;
}

/// The color of the ship on the chart, or null when the chart does not have it.
fn colorOf(ov: *overlay.Store, mmsi: u32) ?overlay.Token {
    var name: [64]u8 = undefined;
    const id = std.fmt.bufPrint(&name, ais_id ++ "/t{d}", .{mmsi}) catch unreachable;
    ov.mu.lock();
    defer ov.mu.unlock();
    return (ov.objs.get(id) orelse return null).token;
}

fn waitForColor(rig: *Rig, mmsi: u32, want: ?overlay.Token) !void {
    const until = broker.monoMs() + deadline_ms;
    while (broker.monoMs() < until) : (broker.sleepMs(20)) {
        if (std.meta.eql(colorOf(rig.ov, mmsi), want)) return;
    }
    std.debug.print("\n{d}: want {any}, and the chart has {any}\n", .{ mmsi, want, colorOf(rig.ov, mmsi) });
    return error.TimedOut;
}

test "a ship at anchor that the speed limit hides rings and shows until it is well clear" {
    var rig = try Rig.init(std.testing.allocator);
    defer rig.deinit();
    try rig.start();
    try rig.h.configSet(ais_id, "{\"min_sog\":2}");

    const still = struct {
        fn publish(r: *Rig, mmsi: u32, sog: ?f64, north_m: f64, east_m: f64) !void {
            try r.ais.upsert(.{ .mmsi = mmsi, .lat = latAt(north_m), .lon = lonAt(east_m), .sog = sog, .ts_ms = broker.wallMs() }, test_source);
        }
    }.publish;
    const unknown_mmsi: u32 = 899000103;
    const raft_mmsi: u32 = 970899001;

    // Own ship is 10 km away and makes north at 5 m/s: 2000 s to go. All four lie
    // still, and two of them do not say so or must not be hidden.
    try publishOwnShip(rig.vessels, -10_000);
    try still(&rig, target_mmsi, 0, 0, offset_m);
    try still(&rig, other_mmsi, 0, 0, 5_000);
    try still(&rig, unknown_mmsi, null, 0, 5_000);
    try still(&rig, raft_mmsi, 0, 0, 5_000);
    try waitForColor(&rig, unknown_mmsi, .target);
    try waitForColor(&rig, raft_mmsi, .target_danger);
    try must(picksHave(rig.ov, "Rescue transmitter"), "the beacon says what it is");
    try std.testing.expectEqual(null, colorOf(rig.ov, target_mmsi));
    try std.testing.expectEqual(null, colorOf(rig.ov, other_mmsi));
    try must(!alarmed(rig.log), "no alarm at 2000 s");
    // The line of the plugin says that two are left out.
    const p = rig.h.find(ais_id) orelse return error.PluginNotLoaded;
    try waitFor(p, struct {
        fn ready(s: *broker.Plugin) bool {
            return std.mem.indexOf(u8, s.status(), "2 targets, 0 in CPA alarm, 2 slow hidden") != null;
        }
    }.ready);

    // 200 s to go: the one ahead rings and is red. The one 5 km abeam stays hidden.
    try publishOwnShip(rig.vessels, -1_000);
    try waitFor(rig.log, alarmed);
    try waitForColor(&rig, target_mmsi, .target_danger);
    try std.testing.expectEqual(null, colorOf(rig.ov, other_mmsi));

    // Past it by 200 m the alarm is over, and the ship still shows.
    try publishOwnShip(rig.vessels, 200);
    try waitForColor(&rig, target_mmsi, .target);
    broker.sleepMs(1_500);
    try waitForColor(&rig, target_mmsi, .target);

    // Well clear, it is hidden again.
    try publishOwnShip(rig.vessels, 3_000);
    try waitForColor(&rig, target_mmsi, null);
    try std.testing.expectEqual(@as(usize, 1), rig.log.count("AIS CPA alarm"));
    try must(!rig.log.has("trapped"), "nothing trapped");
}

fn distressAlarms(log: *LogSink) usize {
    return log.count("AIS distress signal");
}

test "a person in the water sounds with the first signal, whatever the boat does, and one time" {
    var rig = try Rig.init(std.testing.allocator);
    defer rig.deinit();
    try rig.start();
    // The switch of the collision alarm is about ships.
    try rig.h.configSet(ais_id, "{\"cpa_alarm\":false}");
    const person_mmsi: u32 = 972899001;
    const call = struct {
        fn send(r: *Rig) !void {
            try r.ais.upsert(.{ .mmsi = person_mmsi, .lat = latAt(0), .lon = lonAt(offset_m), .sog = 0, .ts_ms = broker.wallMs() }, test_source);
        }
    }.send;

    // The boat is 1 km past the person and sails on at 5 m/s.
    try publishOwnShip(rig.vessels, 1_000);
    try call(&rig);
    try waitFor(rig.log, struct {
        fn ready(log: *LogSink) bool {
            return distressAlarms(log) == 1;
        }
    }.ready);
    _ = try answerAll(&rig);

    // It comes back to the person, close by. The answer holds, and nothing sounds
    // about a ship that comes near.
    for ([_]f64{ 600, 300, 100, 0, -100 }) |north_m| {
        try publishOwnShip(rig.vessels, north_m);
        try call(&rig);
        broker.sleepMs(300);
    }
    try std.testing.expectEqual(@as(usize, 1), distressAlarms(rig.log));
    try must(!alarmed(rig.log), "no alarm about a ship");
    try must(picksHave(rig.ov, "Person in the water"), "the symbol says what it is");
    try must(!picksHave(rig.ov, "CPA"), "a person does not pass");
    try must(!rig.log.has("trapped"), "nothing trapped");
}

test "the list has the time since the last report of a silent target, and the alarm of a person stays" {
    var rig = try Rig.init(std.testing.allocator);
    defer rig.deinit();
    try rig.start();
    try must(rig.br.setTableOpen(ais_id, "targets", true), "the list opens");
    const Row = struct {
        /// The last cells of the row of MMSI: the state, and the seconds since its report
        fn has(r: *Rig, mmsi: u32, state: ?[]const u8, silent: bool) !bool {
            var out: std.ArrayList(u8) = .empty;
            defer out.deinit(std.testing.allocator);
            _ = try r.br.tableRowsJson(ais_id, "targets", "", true, &out);
            const read = try std.json.parseFromSlice(std.json.Value, std.testing.allocator, out.items, .{});
            defer read.deinit();
            var id_buf: [16]u8 = undefined;
            const id = try std.fmt.bufPrint(&id_buf, "t{d}", .{mmsi});
            for (read.value.object.get("rows").?.array.items) |row| {
                if (!std.mem.eql(u8, row.object.get("id").?.string, id)) continue;
                const cells = row.object.get("cells").?.array.items;
                const said = cells[cells.len - 2];
                const right = if (state) |s| said == .string and std.mem.eql(u8, said.string, s) else said == .null;
                return right and (cells[cells.len - 1] != .null) == silent;
            }
            return false;
        }
        fn wait(r: *Rig, mmsi: u32, state: ?[]const u8, silent: bool) !void {
            for (0..200) |_| {
                // A new place of the boat makes the plugin look again.
                try publishOwnShip(r.vessels, 1_000);
                if (try has(r, mmsi, state, silent)) return;
                broker.sleepMs(50);
            }
            std.debug.print("no row of {d} with {?s}, silent {}\n", .{ mmsi, state, silent });
            return error.TimedOut;
        }
    };
    for ([_]struct { u32, i64, ?[]const u8, bool }{
        .{ 972899001, 0, "alarm", false },
        .{ 972899001, 240_000, "alarm", true },
        .{ 899000007, 0, null, false },
        .{ 899000008, 100_000, "old", true },
    }) |case| {
        const mmsi, const age_ms, const state, const silent = case;
        try rig.ais.upsert(.{ .mmsi = mmsi, .lat = latAt(5_000), .lon = lonAt(5_000), .sog = 5, .ts_ms = broker.wallMs() - age_ms }, test_source);
        try Row.wait(&rig, mmsi, state, silent);
    }
    // Somebody tests a beacon right ahead of the boat, inside the limit of the collision
    // alarm. That is about ships, and nobody waits there.
    try rig.ais.upsert(.{ .mmsi = 974899001, .lat = latAt(1_500), .lon = lonAt(0), .sog = 0, .under_test = true, .ts_ms = broker.wallMs() }, test_source);
    try Row.wait(&rig, 974899001, null, false);
    for (0..10) |_| {
        try publishOwnShip(rig.vessels, 1_000);
        broker.sleepMs(50);
    }
    try must(try Row.has(&rig, 974899001, null, false), "a test is no alarm");
    const p = rig.h.find(ais_id) orelse return error.PluginNotLoaded;
    try waitFor(p, struct {
        fn ready(x: *broker.Plugin) bool {
            return std.mem.indexOf(u8, x.status(), " targets, 0 in CPA alarm") != null;
        }
    }.ready);
}

test "a beacon calls with no place, a test is silent, and the place comes later" {
    var rig = try Rig.init(std.testing.allocator);
    defer rig.deinit();
    try rig.start();
    const once = struct {
        fn ready(log: *LogSink) bool {
            return distressAlarms(log) == 1;
        }
    }.ready;
    // Somebody tests a beacon, close by. No position of the boat, and none is needed.
    try rig.ais.upsert(.{ .mmsi = 974899001, .lat = latAt(0), .lon = lonAt(0), .under_test = true, .ts_ms = broker.wallMs() }, test_source);
    try waitForColor(&rig, 974899001, .target_danger);
    try must(picksHave(rig.ov, "Emergency beacon, only a test"), "the chart says that it is a test");

    // A true one, that does not know its place yet.
    try rig.ais.upsert(.{ .mmsi = 972899001, .ts_ms = broker.wallMs() }, test_source);
    try waitFor(rig.log, once);
    try must(rig.log.has("sends a distress signal and no position"), "the alarm says that the place is not known");
    _ = try answerAll(&rig);

    // The place comes: other words, the same alarm, and the answer holds.
    try rig.ais.upsert(.{ .mmsi = 972899001, .lat = latAt(0), .lon = lonAt(0), .ts_ms = broker.wallMs() }, test_source);
    try waitForColor(&rig, 972899001, .target_danger);
    broker.sleepMs(500);
    var held = try Held.read(std.testing.allocator, rig.br);
    defer held.deinit();
    try std.testing.expectEqual(@as(usize, 1), held.list().len);
    try std.testing.expectEqualStrings("Person in the water sends a distress signal", held.at(0).get("body").?.string);
    try must(held.at(0).get("acknowledged").?.bool, "the answer holds");

    // Nobody heard it for longer than it stays on the chart, and it calls again.
    try rig.ais.upsert(.{ .mmsi = 972899001, .lat = latAt(0), .lon = lonAt(0), .ts_ms = broker.wallMs() - 601_000 }, test_source);
    try waitForColor(&rig, 972899001, null);
    try rig.ais.upsert(.{ .mmsi = 972899001, .lat = latAt(0), .lon = lonAt(0), .ts_ms = broker.wallMs() }, test_source);
    try waitForColor(&rig, 972899001, .target_danger);
    broker.sleepMs(500);
    var again = try Held.read(std.testing.allocator, rig.br);
    defer again.deinit();
    try std.testing.expectEqual(@as(usize, 1), again.list().len);
    try must(!again.at(0).get("acknowledged").?.bool, "it sounds again");
}

test "a person has the alarm at once, also when Lookout has just refused a ship" {
    var rig = try Rig.init(std.testing.allocator);
    defer rig.deinit();
    try rig.start();
    const p = rig.h.find(ais_id) orelse return error.PluginNotLoaded;
    for (0..256) |i| {
        var key: [32]u8 = undefined;
        const full = rig.br.hold(p.index, p.id, .{
            .severity = .alarm,
            .key = try std.fmt.bufPrint(&key, "cpa:{d}", .{899002000 + i}),
            .title = "AIS CPA alarm",
            .body = "A ship",
        }, false);
        try must(full, "there is room for each of them");
    }
    try publishEncounter(rig.vessels, rig.ais, 0);
    try waitFor(rig.log, struct {
        fn ready(log: *LogSink) bool {
            return log.has("alert refused");
        }
    }.ready);

    // The ship is tried again after five seconds. The person does not wait for that.
    const from = broker.monoMs();
    try rig.ais.upsert(.{ .mmsi = 972899001, .ts_ms = broker.wallMs() }, test_source);
    try waitFor(rig.log, struct {
        fn ready(log: *LogSink) bool {
            return distressAlarms(log) == 1;
        }
    }.ready);
    try must(broker.monoMs() - from < 3_000, "the person has the alarm at once");
}

/// Boats at their moorings that own ship passed a moment ago, 16 in a row.
fn publishHarbor(ais: *aisstore.AisStore, count: usize) !void {
    for (0..count) |i| try ais.upsert(.{
        .mmsi = 899100000 + @as(u32, @intCast(i)),
        .lat = latAt(-25 - 12 * @as(f64, @floatFromInt(i / 16))),
        .lon = lonAt(25 + 12 * @as(f64, @floatFromInt(i % 16))),
        .sog = 0,
        .cog = 0,
        .ts_ms = broker.wallMs(),
    }, test_source);
}

test "a ship that comes sounds behind any number of nearer ships, and shows" {
    // The most that Lookout keeps is 4096. The ship that comes is one of them.
    for ([_]usize{ 255, 256, 2000, 4095 }) |count| {
        var rig = try Rig.init(std.testing.allocator);
        defer rig.deinit();
        try rig.start();

        try publishOwnShip(rig.vessels, 0);
        try publishHarbor(rig.ais, count);
        try publishTarget(rig.ais, target_mmsi, "SPECKLED KETTLE", gap_m, offset_m);
        waitFor(rig.log, alarmed) catch |e| {
            std.debug.print("\nno alarm behind {d} ships\n", .{count});
            return e;
        };
        try must(rig.log.count("AIS CPA alarm") == 1, "only the ship that comes sounds");
        try waitForColor(&rig, target_mmsi, .target_danger);
        try must(!rig.log.has("trapped"), "nothing trapped");
    }
}

test "a ship and a person sound when Lookout has more ships than it keeps" {
    var rig = try Rig.init(std.testing.allocator);
    defer rig.deinit();
    try rig.start();
    try publishOwnShip(rig.vessels, 0);
    try publishHarbor(rig.ais, 5000);
    const from = broker.monoMs();
    try publishTarget(rig.ais, target_mmsi, "SPECKLED KETTLE", gap_m, offset_m);
    try rig.ais.upsert(.{ .mmsi = 972899001, .ts_ms = broker.wallMs() }, test_source);
    try waitFor(rig.log, struct {
        fn ready(log: *LogSink) bool {
            return alarmed(log) and distressAlarms(log) == 1;
        }
    }.ready);
    try must(broker.monoMs() - from < 5_000, "the alarm is in time");
}

test "a ship that comes in a burst with one time keeps its place" {
    // From Iris: one more ship at rest took the place of the one that comes.
    var rig = try Rig.init(std.testing.allocator);
    defer rig.deinit();
    const now = broker.wallMs();
    for (0..4096 + 9) |i| try rig.ais.upsert(.{
        .mmsi = if (i < 4096) 899100000 + @as(u32, @intCast(i)) else 899200000 + @as(u32, @intCast(i - 4096)),
        .lat = latAt(if (i == 4103) gap_m else -25 - @as(f64, @floatFromInt(i / 16))),
        .lon = lonAt(offset_m),
        .sog = if (i == 4103) closing_mps else 0,
        .cog = 180,
        .name = if (i == 4103) "SPECKLED KETTLE" else null,
        .ts_ms = now,
    }, test_source);
    try rig.start();
    try publishOwnShip(rig.vessels, 0);
    try waitFor(rig.log, alarmed);
    try must(rig.log.has("SPECKLED KETTLE"), "the ship that comes sounds");
}

test "a ship that is heard one time sounds, and stays an alarm when it is gone" {
    var rig = try Rig.init(std.testing.allocator);
    defer rig.deinit();
    try rig.start();
    try publishOwnShip(rig.vessels, 0);
    for (0..5) |_| {
        // Heard, and out of the store at the next moment.
        try publishTarget(rig.ais, target_mmsi, null, gap_m, offset_m);
        broker.sleepMs(300);
        _ = try rig.ais.evict(broker.wallMs() + 700_000);
        broker.sleepMs(300);
        try publishOwnShip(rig.vessels, 0);
    }
    var held = try Held.read(std.testing.allocator, rig.br);
    defer held.deinit();
    try must(held.list().len == 1, "one ship is one alarm, and it stays");
}

test "two ships with one number sound for the one that comes" {
    var rig = try Rig.init(std.testing.allocator);
    defer rig.deinit();
    try rig.start();
    for (0..12) |i| {
        try publishOwnShip(rig.vessels, 0);
        // One goes away far behind, and the other one comes.
        if (i % 2 == 0) try publishTarget(rig.ais, target_mmsi, "FAR", -30_000, 9_000) else try publishTarget(rig.ais, target_mmsi, "NEAR", gap_m, offset_m);
        // An uneven beat, as the plugin looks at the ships each half second.
        broker.sleepMs(330 + 70 * @as(u32, @intCast(i % 3)));
    }
    var held = try Held.read(std.testing.allocator, rig.br);
    defer held.deinit();
    try must(held.list().len == 1, "it is one alarm");
}
