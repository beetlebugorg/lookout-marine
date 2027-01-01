//! The signs and the names of areas that the view shows only a part of.
//!
//! A chart tile has the sign of an area at one point, near its middle. In a view
//! of its corner there was only a border, and nothing said what it is
//! (tile57#126, S-52 PresLib 6.2.2). When the view comes to rest, tile57
//! gives the signs that it lacks as one tile for the whole world, and the map
//! draws it as a source of its own. It only adds signs, and all of them change in
//! one frame.
//!
//! THREADING. `step` runs under the api lock, once for each tick. The call to tile57
//! takes some milliseconds, so it has a thread of its own, one at a time, that
//! ends with its answer. A worker of the map calls `fetch`.

const std = @import("std");
const cc = @import("../c.zig").c;
const ct = @import("charttable");
const Lock = @import("../lock.zig").Lock;
const RwLock = @import("../lock.zig").RwLock;
const Tiles = @import("tiles.zig").Tiles;

/// The name of the source, which tile57_style_build looks for.
pub const source_name = "signs";

/// The source in the template of a style. tile57 makes the layers for it.
pub const source_json = "\"" ++ source_name ++ "\":{\"type\":\"vector\",\"tiles\":[\"" ++ source_name ++
    "/{z}/{x}/{y}\"],\"maxzoom\":0,\"encoding\":\"mlt\"},";

/// How long a view must be still.
const rest_ms: i64 = 150;
/// A view that follows the ship never rests, so then this is the time between two calls.
const longest_ms: i64 = 2000;
/// While the thread works
pub const look_ms: c_int = 16;
/// Under this a view is the same: points on the screen, levels, and degrees.
const same_px: f64 = 8;
const same_zoom: f64 = 0.02;
const same_deg: f64 = 1;
/// The way of the own ship that is worth a new call: it can come to a sign.
const ship_px: f64 = 20;
/// S-52 PresLib 8.5.2: a new sign stays this far from the own ship.
const clear_mm: f64 = 20;

/// A view, in the zoom of lookout.h, which is the one of tile57 too.
pub const View = struct {
    lon: f64,
    lat: f64,
    zoom: f64,
    rotation_deg: f64,
    w: u32,
    h: u32,
    /// The step of the scale (`Tiles.stepAt`), which says which charts show. It can change
    /// between two views that are the same by all else.
    step: u4 = 0,

    /// The way between two places, each LON LAT, in points on the screen.
    fn way(v: View, a: [2]f64, b: [2]f64) f64 {
        const world = std.math.exp2(v.zoom) * 256;
        const dx = @mod(a[0] - b[0] + 180, 360) - 180;
        return std.math.hypot(dx / 360 * world, (north(a[1]) - north(b[1])) * world);
    }

    fn middle(v: View) [2]f64 {
        return .{ v.lon, v.lat };
    }

    fn north(lat: f64) f64 {
        const s = @sin(std.math.clamp(lat, -85, 85) * std.math.pi / 180);
        return @log((1 + s) / (1 - s)) / (4 * std.math.pi);
    }

    fn turned(a: View, b: View) f64 {
        return @abs(@mod(a.rotation_deg - b.rotation_deg + 180, 360) - 180);
    }

    fn same(a: View, b: View) bool {
        return a.w == b.w and a.h == b.h and @abs(a.zoom - b.zoom) < same_zoom and
            a.turned(b) < same_deg and b.way(a.middle(), b.middle()) < same_px;
    }

    /// If the signs of `a` still help in `b`. A finger that moved on got there.
    fn near(a: View, b: View) bool {
        return @abs(a.zoom - b.zoom) < 0.5 and
            b.way(a.middle(), b.middle()) < 0.25 * @as(f64, @floatFromInt(@min(b.w, b.h)));
    }

    /// The part of the view that is free when something covers its foot, `points` high. A
    /// sign under the bar is hidden, and an area that reaches above it has room there.
    pub fn above(v: View, points: f64) View {
        const all: f64 = @floatFromInt(v.h);
        // A foot of more than half the view is a page over the chart.
        const cut = @round(std.math.clamp(points, 0, all / 2));
        const up = cut / 2 / (std.math.exp2(v.zoom) * 256);
        const turn = std.math.degreesToRadians(v.rotation_deg);
        var free = v;
        free.h = @intFromFloat(@max(1, all - cut));
        free.lon -= up * @sin(turn) * 360;
        const to = north(v.lat) + up * @cos(turn);
        free.lat = std.math.radiansToDegrees(std.math.asin(std.math.tanh(2 * std.math.pi * to)));
        return free;
    }

    /// `v` in the scale of `whole`, which can have another latitude: the zoom changes, and
    /// the size with it, so the ground stays the same.
    fn inScaleOf(v: View, whole: View) View {
        const rad = std.math.pi / 180.0;
        const by = @cos(v.lat * rad) / @cos(whole.lat * rad);
        var out = v;
        out.zoom += @log2(by);
        out.w = @intFromFloat(@max(1, @floor(@as(f64, @floatFromInt(v.w)) * by)));
        out.h = @intFromFloat(@max(1, @floor(@as(f64, @floatFromInt(v.h)) * by)));
        return out;
    }

    /// The part above a foot of `points`, with the same charts as the whole view. A step of
    /// the scale begins at a latitude too, and tile57 takes the one in the middle of the
    /// view that it gets. `tiles` has `stepIn`. After a pan the charts can be those of the scale
    /// at another latitude, `scale_lat` (`Tiles.scaleLat`).
    pub fn uncovered(v: View, points: f64, scale_lat: f64, tiles: anytype) View {
        const part = v.above(points);
        var there = v;
        there.lat = scale_lat;
        const all = [_]View{ part, part.inScaleOf(v), part.inScaleOf(there) };
        // The tiles of a level begin at a whole or a half zoom. The right charts come before
        // the right level.
        for (all) |p| if (@floor(p.zoom * 2) == @floor(v.zoom * 2) and tiles.stepIn(p.lat, p.zoom) == v.step) return p;
        for (all) |p| if (tiles.stepIn(p.lat, p.zoom) == v.step) return p;
        return v;
    }

    /// The own ship, when it can be in the view.
    fn ship(v: View, at: ?[2]f64) ?[2]f64 {
        const p = at orelse return null;
        const reach = std.math.hypot(@as(f64, @floatFromInt(v.w)), @as(f64, @floatFromInt(v.h)));
        return if (v.way(p, v.middle()) < reach) p else null;
    }
};

pub const Signs = struct {
    alloc: std.mem.Allocator,
    engine_mu: *RwLock,

    // ---- Of the thread that drives the map
    /// The last view that was not the same as the one before, and when it came
    seen: ?View = null,
    seen_ms: i64 = 0,
    /// When the view began to move after a rest
    moves_ms: i64 = 0,
    /// What the last call was about
    asked: ?Ask = null,
    asked_ms: i64 = 0,
    /// Goes up when the charts or the settings are others.
    round: u32 = 0,
    /// The step of the last view
    at_step: ?u4 = null,
    /// The round of the tile that the map has
    shown: u32 = 0,
    work: ?Work = null,

    // ---- Of both
    mu: Lock = .{},
    /// The tile. Empty: the view lacks no sign.
    tile: []const u8 = "",

    const Ask = struct { view: View, ship: ?[2]f64, round: u32 };
    const Work = struct { thread: std.Thread, job: *Job };

    const Job = struct {
        ask: Ask,
        mariner: cc.tile57_mariner,
        tiles: *Tiles,
        engine_mu: *RwLock,
        bytes: [*c]u8 = null,
        len: usize = 0,
        ok: bool = false,
        done: std.atomic.Value(bool) = .init(false),

        fn run(j: *Job) void {
            defer j.done.store(true, .release);
            // Shared, as for a tile: the call only reads the charts.
            j.engine_mu.lockShared();
            defer j.engine_mu.unlockShared();
            j.tiles.mu.lock();
            const compose = j.tiles.compose;
            j.tiles.mu.unlock();
            const v = j.ask.view;
            const clear: ?cc.tile57_clear = if (j.ask.ship) |s| .{ .lon = s[0], .lat = s[1], .mm = clear_mm } else null;
            var err: cc.tile57_error = undefined;
            j.ok = cc.tile57_compose_signs(
                compose orelse return,
                v.lon,
                v.lat,
                v.zoom,
                std.math.degreesToRadians(v.rotation_deg),
                v.w,
                v.h,
                &j.mariner,
                if (clear) |*p| p else null,
                &j.bytes,
                &j.len,
                &err,
            ) == cc.TILE57_OK;
        }
    };

    pub fn init(alloc: std.mem.Allocator, engine_mu: *RwLock) Signs {
        return .{ .alloc = alloc, .engine_mu = engine_mu };
    }

    /// After the map, whose workers call `fetch`, and before the charts close.
    pub fn deinit(self: *Signs) void {
        if (self.work) |w| self.end(w);
        self.work = null;
        self.alloc.free(self.tile);
        self.tile = "";
    }

    fn end(self: *Signs, w: Work) void {
        w.thread.join();
        if (w.job.bytes != null) cc.tile57_free(w.job.bytes);
        self.alloc.destroy(w.job);
    }

    /// The charts, or the settings that say which signs there are, changed.
    pub fn again(self: *Signs) void {
        self.round +%= 1;
    }

    pub fn source(self: *Signs) ct.cache.Source {
        return .{ .ptr = self, .fetch = fetch, .kind = .vector, .encoding = .mlt, .minzoom = 0, .maxzoom = 0 };
    }

    fn fetch(ptr: ?*anyopaque, a: std.mem.Allocator, _: ct.coord.TileId) ct.cache.Fetch {
        const self: *Signs = @ptrCast(@alignCast(ptr.?));
        self.mu.lock();
        defer self.mu.unlock();
        if (self.tile.len == 0) return .empty;
        return .{ .bytes = a.dupe(u8, self.tile) catch return .failed };
    }

    pub const Step = struct {
        /// The tile is another one, so the map must ask for it.
        changed: bool = false,
        /// When to call again, or null when nothing comes.
        wait_ms: ?c_int = null,
    };

    pub fn step(self: *Signs, tiles: *Tiles, view: View, at: ?[2]f64, mariner: cc.tile57_mariner, now: i64) Step {
        var out: Step = .{};
        // At another step the map shows other charts, and the signs of before stand on
        // areas that are not there. They go now, and not when the new ones come.
        if (self.at_step) |before| if (before != view.step) {
            self.again();
            out.changed = self.wipe();
        };
        self.at_step = view.step;
        if (self.work) |w| if (w.job.done.load(.acquire)) {
            const ask = w.job.ask;
            if (w.job.ok) {
                // Late, for a view of before or for charts that are gone: not shown.
                if (ask.round == self.round and ask.view.near(view)) {
                    if (self.take(if (w.job.bytes == null) "" else w.job.bytes[0..w.job.len])) |other| {
                        out.changed = other;
                        self.shown = ask.round;
                    } else |_| {
                        // No memory for the new ones: ask again.
                        self.asked = null;
                        if (ask.round != self.shown) out.changed = self.wipe();
                    }
                } else self.asked = null;
            } else if (ask.round == self.round and ask.round != self.shown) {
                // No answer for the new charts. The signs of the old ones must not stay.
                out.changed = self.wipe();
                self.shown = ask.round;
            }
            self.end(w);
            self.work = null;
        };
        if (self.seen == null or !self.seen.?.same(view)) {
            if (now - self.seen_ms >= rest_ms) self.moves_ms = now;
            self.seen = view;
            self.seen_ms = now;
        }
        const ship = view.ship(at);
        if (self.asked) |a| {
            const sailed = if (ship) |s| a.ship == null or view.way(s, a.ship.?) > ship_px else false;
            if (a.round == self.round and a.view.same(view) and !sailed) {
                if (self.work != null) out.wait_ms = look_ms;
                return out;
            }
        }
        if (self.work != null) {
            out.wait_ms = look_ms;
            return out;
        }
        const due = @min(self.seen_ms + rest_ms, @max(self.asked_ms, self.moves_ms) + longest_ms);
        if (now < due) {
            out.wait_ms = @intCast(due - now);
            return out;
        }
        self.start(.{ .view = view, .ship = ship, .round = self.round }, tiles, mariner);
        self.asked_ms = now;
        out.wait_ms = look_ms;
        return out;
    }

    fn start(self: *Signs, ask: Ask, tiles: *Tiles, mariner: cc.tile57_mariner) void {
        // With no memory or no thread, nothing is asked yet, and the next step tries again.
        self.asked = null;
        const job = self.alloc.create(Job) catch return;
        job.* = .{ .ask = ask, .mariner = mariner, .tiles = tiles, .engine_mu = self.engine_mu };
        const thread = std.Thread.spawn(.{}, Job.run, .{job}) catch return self.alloc.destroy(job);
        self.asked = ask;
        self.work = .{ .thread = thread, .job = job };
    }

    /// True when the bytes are others. With the same ones the map does no work.
    fn take(self: *Signs, bytes: []const u8) error{OutOfMemory}!bool {
        if (std.mem.eql(u8, bytes, self.tile)) return false;
        const copy = try self.alloc.dupe(u8, bytes);
        self.mu.lock();
        defer self.mu.unlock();
        self.alloc.free(self.tile);
        self.tile = copy;
        return true;
    }

    fn wipe(self: *Signs) bool {
        if (self.tile.len == 0) return false;
        self.mu.lock();
        defer self.mu.unlock();
        self.alloc.free(self.tile);
        self.tile = "";
        return true;
    }
};

// ---- tests -----------------------------------------------------------------

const t = std.testing;

const harbor: View = .{ .lon = -76.48, .lat = 38.97, .zoom = 15, .rotation_deg = 0, .w = 800, .h = 600 };

/// Points on the screen to the east
fn east(v: View, px: f64) View {
    var to = v;
    to.lon += px / (std.math.exp2(v.zoom) * 256) * 360;
    return to;
}

const Rig = struct {
    engine_mu: RwLock = .{},
    tiles: Tiles = undefined,
    signs: Signs = undefined,

    fn init(r: *Rig) void {
        r.* = .{};
        r.tiles = Tiles.init(t.allocator, &r.engine_mu);
        r.signs = Signs.init(t.allocator, &r.engine_mu);
    }
    fn deinit(r: *Rig) void {
        r.signs.deinit();
        r.tiles.deinit();
    }
    fn step(r: *Rig, v: View, ship: ?[2]f64, now: i64) Signs.Step {
        return r.signs.step(&r.tiles, v, ship, std.mem.zeroes(cc.tile57_mariner), now);
    }
    /// The answer of the thread is here, but nobody took it yet.
    fn finish(r: *Rig) !*Signs.Job {
        const job = (r.signs.work orelse return error.NoWork).job;
        while (!job.done.load(.acquire)) std.Thread.yield() catch {};
        return job;
    }
    /// As if tile57 gave these bytes
    fn answer(r: *Rig, bytes: []const u8) !void {
        const job = try r.finish();
        const p: [*]u8 = @ptrCast(std.c.malloc(bytes.len) orelse return error.OutOfMemory);
        @memcpy(p[0..bytes.len], bytes);
        job.bytes = p;
        job.len = bytes.len;
        job.ok = true;
    }
};

test "signs: the free part of a view is above the bar, also when the chart is turned" {
    // The middle of the free part is 40 points up the screen. Up is north here.
    const free = harbor.above(80);
    try t.expectEqual(520, free.h);
    try t.expectEqual(harbor.w, free.w);
    try t.expectApproxEqAbs(40, harbor.way(free.middle(), harbor.middle()), 1e-6);
    try t.expect(free.lat > harbor.lat and free.lon == harbor.lon);
    // A chart turned by 90 degrees to the right has the west at the top.
    var v = harbor;
    v.rotation_deg = 90;
    const west = v.above(80);
    try t.expectApproxEqAbs(40, harbor.way(west.middle(), harbor.middle()), 1e-6);
    try t.expect(west.lon < harbor.lon);
    try t.expectApproxEqAbs(harbor.lat, west.lat, 1e-9);
    // Nothing covers the view, or a page covers most of it.
    try t.expectEqual(harbor.h, harbor.above(0).h);
    try t.expectApproxEqAbs(harbor.lat, harbor.above(0).lat, 1e-9);
    try t.expectEqual(300, harbor.above(550).h);
    // A higher bar is another view.
    try t.expect(!harbor.above(80).same(harbor.above(120)));
}

test "signs: the free part of a view has the charts of the whole view" {
    // More detailed charts begin at 1 in 90,000, as in tile57.
    const Steps = struct {
        fn stepIn(_: @This(), lat: f64, zoom: f64) ?u4 {
            const meters = 40075016.68557849 / 512.0 * @cos(lat * std.math.pi / 180.0) / std.math.exp2(zoom);
            return if (meters / 0.00028 > 90000) 5 else 7;
        }
    };
    const steps: Steps = .{};
    var v: View = .{ .lon = -123, .lat = 48.54166665, .zoom = 0, .rotation_deg = 0, .w = 640, .h = 420 };
    // The zoom at which the middle is just outside of the step, and one just inside
    const edge = @log2(40075016.68557849 / 512.0 * @cos(v.lat * std.math.pi / 180.0) / 0.00028 / 90000);
    for ([_]f64{ -1e-6, 1e-6 }) |by| for ([_]f64{ 0, 90, 180, 217 }) |turn| {
        v.zoom = edge + by;
        v.rotation_deg = turn;
        v.step = steps.stepIn(v.lat, v.zoom).?;
        const part = v.uncovered(100, v.lat, steps);
        try t.expectEqual(v.step, steps.stepIn(part.lat, part.zoom).?);
        // It is the same ground, to a point of the screen.
        try t.expectApproxEqAbs(50, v.way(part.middle(), v.middle()), 1e-6);
        try t.expect(part.h >= 319 and part.h <= 321 and part.w >= 639 and part.w <= 641);
    };
    // After a pan over the edge the charts are still those of the latitude before.
    for ([_]f64{ -1, 1 }) |by| {
        v.zoom = edge;
        v.rotation_deg = 0;
        v.step = steps.stepIn(v.lat + by, v.zoom).?;
        var panned = v;
        panned.lat -= by;
        const part = panned.uncovered(100, v.lat + by, steps);
        try t.expectEqual(v.step, steps.stepIn(part.lat, part.zoom).?);
    }
    // Away from the edge nothing changes.
    v.zoom = edge + 0.2;
    v.step = 7;
    try t.expectEqual(v.above(100), v.uncovered(100, v.lat, steps));
    // A part with other charts is no answer: then it is the whole view.
    v.step = 3;
    try t.expectEqual(v, v.uncovered(100, v.lat, steps));
}

test "signs: a view is asked about when it rests, and one time" {
    var r: Rig = undefined;
    r.init();
    defer r.deinit();
    try t.expectEqual(rest_ms, r.step(harbor, null, 1000).wait_ms.?);
    // The finger still moves.
    try t.expectEqual(rest_ms, r.step(east(harbor, 100), null, 1100).wait_ms.?);
    try t.expect(r.signs.work == null);
    try t.expectEqual(look_ms, r.step(east(harbor, 100), null, 1250).wait_ms.?);
    _ = try r.finish();
    // The wobble of a view that follows the ship is no other view.
    try t.expectEqual(null, r.step(east(harbor, 103), null, 1300).wait_ms);
    try t.expectEqual(null, r.step(east(harbor, 100), null, 9000).wait_ms);
    try t.expect(r.signs.work == null);
    // Other charts, or other settings
    r.signs.again();
    try t.expectEqual(look_ms, r.step(east(harbor, 100), null, 9100).wait_ms.?);
}

test "signs: with no answer for new charts the signs of the old ones go" {
    var r: Rig = undefined;
    r.init();
    defer r.deinit();
    _ = r.step(harbor, null, 1000);
    _ = r.step(harbor, null, 1000 + rest_ms);
    try r.answer("signs");
    try t.expect(r.step(harbor, null, 1200 + rest_ms).changed);
    // The same charts, and a call that fails: the signs still stand on their areas.
    _ = r.step(east(harbor, 50), null, 3000);
    _ = r.step(east(harbor, 50), null, 3000 + rest_ms);
    _ = try r.finish();
    try t.expect(!r.step(east(harbor, 50), null, 3200 + rest_ms).changed);
    try t.expectEqualStrings("signs", r.signs.tile);
    // Other charts
    r.signs.again();
    _ = r.step(east(harbor, 50), null, 6000);
    _ = try r.finish();
    try t.expect(r.step(east(harbor, 50), null, 6100).changed);
    try t.expectEqualStrings("", r.signs.tile);
}

test "signs: a small zoom that brings other charts brings their signs" {
    var r: Rig = undefined;
    r.init();
    defer r.deinit();
    _ = r.step(harbor, null, 1000);
    _ = r.step(harbor, null, 1200);
    try r.answer("of the wide chart");
    // The answer comes late, when the finer chart is on the screen.
    var fine = harbor;
    fine.zoom += 0.001;
    fine.step = 1;
    try t.expect(harbor.same(fine));
    try t.expect(!r.step(fine, null, 1210).changed);
    try t.expectEqualStrings("", r.signs.tile);
    try r.answer("of the fine chart");
    try t.expect(r.step(fine, null, 1220).changed);
    try t.expectEqual(null, r.step(fine, null, 9000).wait_ms);
    // Back: the signs of the fine chart go at once, and not when the answer comes.
    const back = r.step(harbor, null, 9100);
    try t.expect(back.changed);
    try t.expectEqual(look_ms, back.wait_ms.?);
    try t.expectEqualStrings("", r.signs.tile);
    // The call fails.
    _ = try r.finish();
    try t.expect(!r.step(harbor, null, 9200).changed);
    try t.expectEqualStrings("", r.signs.tile);
}

test "signs: with no memory for a moment the signs come a little later" {
    var r: Rig = undefined;
    r.init();
    defer r.deinit();
    var none: std.testing.FailingAllocator = .init(t.allocator, .{ .fail_index = 0 });
    _ = r.step(harbor, null, 1000);
    // No memory for the question
    r.signs.alloc = none.allocator();
    try t.expectEqual(look_ms, r.step(harbor, null, 1200).wait_ms.?);
    try t.expect(r.signs.work == null);
    r.signs.alloc = t.allocator;
    _ = r.step(harbor, null, 1300);
    try r.answer("signs");
    // No memory for the answer
    r.signs.alloc = none.allocator();
    try t.expect(!r.step(harbor, null, 1400).changed);
    r.signs.alloc = t.allocator;
    _ = r.step(harbor, null, 1500);
    try r.answer("signs");
    try t.expect(r.step(harbor, null, 1600).changed);
    try t.expectEqualStrings("signs", r.signs.tile);
    try t.expectEqual(null, r.step(harbor, null, 9000).wait_ms);
}

test "signs: a view that never rests is asked about at times" {
    var r: Rig = undefined;
    r.init();
    defer r.deinit();
    var now: i64 = 10_000;
    var v = harbor;
    var calls: usize = 0;
    while (now < 10_000 + 3 * longest_ms) : (now += 50) {
        v = east(v, 10);
        _ = r.step(v, null, now);
        if (r.signs.work != null) {
            calls += 1;
            _ = try r.finish();
        }
    }
    try t.expectEqual(2, calls);
}

test "signs: the answer for a view that is gone is not shown" {
    var r: Rig = undefined;
    r.init();
    defer r.deinit();
    _ = r.step(harbor, null, 1000);
    _ = r.step(harbor, null, 1200);
    try r.answer("old");
    const far = east(harbor, 700);
    try t.expect(!r.step(far, null, 1210).changed);
    try t.expectEqualStrings("", r.signs.tile);
    // The new view gets its own.
    _ = r.step(far, null, 1400);
    try r.answer("new");
    try t.expect(r.step(far, null, 1410).changed);
    try t.expectEqualStrings("new", r.signs.tile);
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const src = r.signs.source();
    try t.expectEqualStrings("new", src.fetch(src.ptr, arena.allocator(), .{ .z = 0, .x = 0, .y = 0 }).bytes);
    // The same bytes again are no work for the map.
    r.signs.again();
    _ = r.step(far, null, 1600);
    try r.answer("new");
    try t.expect(!r.step(far, null, 1610).changed);
}

test "signs: the own ship that sails through a still view asks again" {
    var r: Rig = undefined;
    r.init();
    defer r.deinit();
    const at = harbor.middle();
    _ = r.step(harbor, at, 1000);
    _ = r.step(harbor, at, 1200);
    _ = try r.finish();
    try t.expectEqual(null, r.step(harbor, east(harbor, 15).middle(), 2000).wait_ms);
    try t.expectEqual(look_ms, r.step(harbor, east(harbor, 25).middle(), 3000).wait_ms.?);
    _ = try r.finish();
    // Far out of the view it is no concern of the signs.
    try t.expectEqual(null, r.step(harbor, east(harbor, 5000).middle(), 4000).wait_ms);
}

test "signs: a view over the line of the date is one view" {
    var a = harbor;
    a.lon = 179.9999;
    var b = harbor;
    b.lon = -179.9999;
    try t.expect(a.way(a.middle(), b.middle()) < 5);
    a.rotation_deg = 359.8;
    try t.expect(a.turned(harbor) < 0.3);
}
