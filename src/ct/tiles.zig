//! Serves composed chart tiles to charttable out of tile57.
//!
//! WHY THIS EXISTS. charttable can read a .pmtiles archive itself, and for a
//! single chart it does — no code here is involved. A chart SET is different:
//! lookout opens a folder of per-cell archives and composes them at runtime
//! through `tile57_compose`, which resolves band handoff and ownership per
//! tile. There is no merged archive to point at, so those tiles arrive
//! through charttable's host-provider door instead.
//!
//! THREADING. charttable raises its asks on the thread that drives the map
//! and parks the tile until someone answers. Composing is far too slow to do
//! inline — it reads archives and stitches faces — so `pump` only takes the
//! asks and queues them; a small pool of workers composes off-thread and
//! calls `respond`, which is safe from any thread. A tile that is merely SLOW
//! is never cached as missing (charttable's parking rule), so a late answer
//! still lands.
//!
//! The compose path is safe to run concurrently: the ownership partition is
//! read-only and the pmtiles readers lock their own lazy directory state. So a
//! worker takes the caller's engine lock SHARED, and the pool composes in
//! parallel. What the lock still excludes is the handful of operations that
//! replace what is being read — opening charts, swapping and closing a
//! composition, trimming the engine's caches, a pick — and those take it
//! exclusively.

const std = @import("std");
const cc = @import("../c.zig").c;
const ct = @import("charttable");
const Lock = @import("../lock.zig").Lock;
const RwLock = @import("../lock.zig").RwLock;
const sleepMs = @import("../lock.zig").sleepMs;

const Request = ct.provider.Request;
const links = @import("../chartlinks.zig");
const Box = links.Box;
const TileKey = links.TileKey;
const MAX_HOLES = links.MAX_HOLES;
const clock = @import("../clock.zig");

/// $LOOKOUT_TILE_PROF=<path>: what the compose pool actually achieved.
///
/// Wall time against summed compose time is the whole question for the pool:
/// equal means the workers ran one at a time, and a ratio near the worker count
/// means they ran together.
const Stats = struct {
    mu: Lock = .{},
    on: bool = false,
    checked: bool = false,
    path: []const u8 = "",
    n: usize = 0,
    compose_us: i64 = 0,
    wait_us: i64 = 0,
    first_us: i64 = 0,
    last_us: i64 = 0,

    fn add(self: *Stats, wait_us: i64, compose_us: i64) void {
        self.mu.lock();
        defer self.mu.unlock();
        if (!self.checked) {
            self.checked = true;
            if (std.c.getenv("LOOKOUT_TILE_PROF")) |p| {
                self.path = std.mem.span(p);
                self.on = true;
            }
        }
        if (!self.on) return;
        const now = clock.ticksUs();
        if (self.n == 0) self.first_us = now - compose_us - wait_us;
        self.n += 1;
        self.compose_us += compose_us;
        self.wait_us += wait_us;
        self.last_us = now;
        if (self.n % 16 != 0) return;
        const wall = self.last_us - self.first_us;
        var buf: [256]u8 = undefined;
        const line = std.fmt.bufPrint(
            &buf,
            "tiles {d}\nwall_ms {d}\ncompose_ms {d}\nlockwait_ms {d}\nparallelism {d:.2}\n",
            .{ self.n, @divTrunc(wall, 1000), @divTrunc(self.compose_us, 1000), @divTrunc(self.wait_us, 1000), if (wall > 0) @as(f64, @floatFromInt(self.compose_us)) / @as(f64, @floatFromInt(wall)) else 0 },
        ) catch return;
        const io = std.Io.Threaded.global_single_threaded.io();
        std.Io.Dir.cwd().writeFile(io, .{ .sub_path = self.path, .data = line }) catch {};
    }
};

var stats: Stats = .{};

/// $LOOKOUT_TILE_WAIT_MS=<ms>: each tile takes at least so long, for a test that looks at
/// the place of a chart before it is there. Read one time.
const Slow = struct {
    checked: std.atomic.Value(bool) = .init(false),
    ms: std.atomic.Value(u32) = .init(0),

    fn wait(self: *Slow, tiles: *Tiles) void {
        if (!self.checked.load(.acquire)) {
            if (std.c.getenv("LOOKOUT_TILE_WAIT_MS")) |v|
                self.ms.store(std.fmt.parseInt(u32, std.mem.span(v), 10) catch 0, .release);
            self.checked.store(true, .release);
        }
        var left = self.ms.load(.acquire);
        while (left > 0 and !tiles.stopping.load(.acquire)) {
            const part = @min(left, 20);
            sleepMs(part);
            left -= part;
        }
    }
};

var slow: Slow = .{};

/// How many compose workers. One per view level was the difference, on the
/// maplibre branch, between a zoom-out filling in over several seconds and
/// filling in as fast as the tiles decode.
const MAX_WORKERS = 4;

/// How long a worker polls an empty queue before standing down. Two seconds
/// outlasts any pan's settling; past it the boat is at anchor and the pool
/// costs nothing.
pub const IDLE_EXIT_MS = 2_000;

/// The latitude that says the scale of the view. The scale of a Mercator chart changes with
/// the latitude, and at some scales other charts begin. So a view near such a scale would
/// change its charts again and again while somebody pans north and south. Only a zoom
/// changes them at once. A pan does it when its scale is a tenth away.
const ScaleLat = struct {
    held: ?struct { lat: f64, zoom: f64 } = null,

    const room = 1.1;

    fn of(self: *ScaleLat, lat: f64, zoom: f64) f64 {
        if (self.held) |h| {
            const by = cosine(lat) / cosine(h.lat);
            if (@abs(zoom - h.zoom) < 1e-6 and by < room and by > 1.0 / room) return h.lat;
        }
        self.held = .{ .lat = lat, .zoom = zoom };
        return lat;
    }

    fn cosine(lat: f64) f64 {
        return @max(@cos(std.math.degreesToRadians(lat)), 0.01);
    }
};

pub const Tiles = struct {
    alloc: std.mem.Allocator,
    provider: ct.provider.Provider,

    /// The compositor to serve from, and the lock that guards every engine
    /// entry. Both are owned by the caller and may be replaced while the
    /// workers run (a library recompose), which is why they are read under
    /// `mu` on every job rather than captured once.
    compose: ?*cc.tile57_compose = null,
    engine_mu: *RwLock,

    mu: Lock = .{},
    queue: std.ArrayListUnmanaged(Request) = .empty,
    /// Jobs a worker has taken but not answered yet. Queue length alone would
    /// read empty in the window where the last tile is still composing.
    in_flight: usize = 0,
    /// Workers standing, detached. They hand the badge in after IDLE_EXIT_MS
    /// with nothing to do and the next ask spawns them again, so an idle
    /// chart holds ZERO ticking threads — the invariant is "no poll that
    /// could be an event", and between interactions there is no event coming
    /// that pump() does not know about first.
    alive: std.atomic.Value(usize) = std.atomic.Value(usize).init(0),
    stopping: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    /// Asks drained from charttable, reused so a frame allocates nothing new.
    asks: std.ArrayListUnmanaged(Request) = .empty,
    /// Tiles that the engine could not make, for the words on the screen. Guarded
    /// by `mu`, as the workers write it.
    holes: std.ArrayListUnmanaged(Hole) = .empty,
    /// Tiles without a byte, though a chart has the ground there. Under `mu` too.
    bare: std.ArrayListUnmanaged(Hole) = .empty,
    /// Under `mu`, as `holes` is.
    failures: u32 = 0,
    /// Goes up with each `forget`, under `mu`.
    turn: u32 = 0,
    /// The step of the last answer of tile57, for the moment when the library is
    /// exchanged.
    step: std.atomic.Value(u8) = .init(0),
    /// Under `mu`.
    scale_lat: ScaleLat = .{},

    /// A tile has other charts at another step of the scale.
    const Hole = struct { at: TileKey, step: u4 };

    /// An ask in the hands of a worker, and the `turn` in which it took it.
    const Job = struct { ask: Request, turn: u32 };

    pub fn init(alloc: std.mem.Allocator, engine_mu: *RwLock) Tiles {
        return .{
            .alloc = alloc,
            .provider = ct.provider.Provider.init(alloc),
            .engine_mu = engine_mu,
        };
    }

    /// Bring the pool up to strength. Called again freely: workers stand
    /// down when idle, and every path that queues work calls this behind it.
    /// Serialized by the api lock like every other mutator here.
    pub fn start(self: *Tiles) void {
        const cpus = std.Thread.getCpuCount() catch 1;
        const want = @min(@max(cpus / 2, 1), MAX_WORKERS);
        while (self.alive.load(.acquire) < want) {
            _ = self.alive.fetchAdd(1, .acq_rel);
            const th = std.Thread.spawn(.{}, worker, .{self}) catch {
                _ = self.alive.fetchSub(1, .acq_rel);
                break;
            };
            th.detach();
        }
    }

    pub fn deinit(self: *Tiles) void {
        self.stopping.store(true, .release);
        // Detached, so joined by handshake: each worker's last act is the
        // decrement, and they wake within a backoff step to see `stopping`.
        while (self.alive.load(.acquire) != 0) sleepMs(1);
        self.queue.deinit(self.alloc);
        self.asks.deinit(self.alloc);
        self.holes.deinit(self.alloc);
        self.bare.deinit(self.alloc);
        self.provider.deinit();
    }

    /// Point the workers at a different composition. A worker reads it under
    /// the engine lock, so the caller holds that lock from here to the close of
    /// the old one.
    pub fn setCompose(self: *Tiles, c: ?*cc.tile57_compose) void {
        self.mu.lock();
        defer self.mu.unlock();
        self.compose = c;
    }

    /// Which charts a view shows, for the variants of charttable: a chart begins at its
    /// own scale and not at a level of tiles. The map asks some times in each update, so
    /// this waits for nobody. ZOOM is the one of charttable.
    pub fn stepAt(self: *Tiles, lat: f64, zoom: f64) u4 {
        if (self.engine_mu.tryLockShared()) {
            defer self.engine_mu.unlockShared();
            self.mu.lock();
            const compose = self.compose;
            const at = self.scale_lat.of(lat, zoom);
            self.mu.unlock();
            if (compose) |c| self.step.store(@min(cc.tile57_compose_step(c, at, zoom + 1), 15), .monotonic);
        }
        return @intCast(self.step.load(.monotonic));
    }

    /// The latitude for the scale of the view at LAT (ScaleLat). The last `stepAt` set it.
    pub fn scaleLat(self: *Tiles, lat: f64) f64 {
        self.mu.lock();
        defer self.mu.unlock();
        return if (self.scale_lat.held) |h| h.lat else lat;
    }

    /// The step of another view, in the zoom of lookout.h, or null while the charts change.
    /// The step of the map stays as it is.
    pub fn stepIn(self: *Tiles, lat: f64, zoom: f64) ?u4 {
        if (!self.engine_mu.tryLockShared()) return null;
        defer self.engine_mu.unlockShared();
        self.mu.lock();
        const compose = self.compose;
        self.mu.unlock();
        return @min(cc.tile57_compose_step(compose orelse return null, lat, zoom), 15);
    }

    /// `ctx` is a Tiles.
    pub fn variant(ctx: ?*anyopaque, lat: f64, zoom: f64) u4 {
        const self: *Tiles = @ptrCast(@alignCast(ctx.?));
        return self.stepAt(lat, zoom);
    }

    /// Drop each ask and each answer. One that a worker has in its hands comes
    /// to nothing. Charttable asks again for the tiles that it still wants.
    pub fn forget(self: *Tiles) void {
        self.mu.lock();
        self.queue.clearRetainingCapacity();
        self.holes.clearRetainingCapacity();
        self.bare.clearRetainingCapacity();
        self.turn +%= 1;
        self.mu.unlock();
        self.provider.reset();
    }

    /// Keep in mind whether the engine made this tile. A late answer from before a
    /// `forget` is about other charts: it neither makes nor removes a hole of now.
    fn made(self: *Tiles, job: Job, ok: bool) void {
        const at: Hole = .{ .at = .{ .z = job.ask.z, .x = @intCast(job.ask.x), .y = @intCast(job.ask.y) }, .step = job.ask.variant };
        self.mu.lock();
        defer self.mu.unlock();
        if (job.turn != self.turn) return;
        // What the tile was before has no meaning now. `noteBare` comes after this.
        for (self.bare.items, 0..) |b, i| if (std.meta.eql(b, at)) {
            _ = self.bare.swapRemove(i);
            break;
        };
        for (self.holes.items, 0..) |h, i| if (std.meta.eql(h, at)) {
            if (ok) _ = self.holes.swapRemove(i);
            return;
        };
        if (ok) return;
        self.failures +%= 1;
        if (self.holes.items.len >= MAX_HOLES) _ = self.holes.orderedRemove(0);
        self.holes.append(self.alloc, at) catch {};
    }

    /// How many tiles the engine could not make. It only grows.
    pub fn failed(self: *Tiles) u32 {
        self.mu.lock();
        defer self.mu.unlock();
        return self.failures;
    }

    /// True when a tile that the engine could not make is a part of this view at STEP.
    /// Past `deepest`, the largest zoom of the charts, the hole is drawn larger.
    pub fn holeIn(self: *Tiles, box: Box, zoom: f64, deepest: f64, step: u4) bool {
        self.mu.lock();
        defer self.mu.unlock();
        for (self.holes.items) |h| if (h.step == step and h.at.shows(@intFromFloat(@floor(deepest)), box, zoom)) return true;
        return false;
    }

    /// Keep in mind that a chart has the ground of this tile, and draws nothing there.
    fn noteBare(self: *Tiles, job: Job) void {
        const at: Hole = .{ .at = .{ .z = job.ask.z, .x = @intCast(job.ask.x), .y = @intCast(job.ask.y) }, .step = job.ask.variant };
        self.mu.lock();
        defer self.mu.unlock();
        if (job.turn != self.turn) return;
        for (self.bare.items) |b| if (std.meta.eql(b, at)) return;
        if (self.bare.items.len >= MAX_HOLES) _ = self.bare.orderedRemove(0);
        self.bare.append(self.alloc, at) catch {};
    }

    /// True when the engine made this tile, and it has nothing in it. That is the one tile
    /// that the map calls failed and that is none.
    pub fn bareAt(self: *Tiles, z: u8, x: u32, y: u32, step: u4) bool {
        const at: Hole = .{ .at = .{ .z = z, .x = @intCast(x), .y = @intCast(y) }, .step = step };
        self.mu.lock();
        defer self.mu.unlock();
        for (self.bare.items) |b| if (std.meta.eql(b, at)) return true;
        return false;
    }

    /// Take charttable's outstanding asks and hand them to the workers. Call
    /// once per frame, from whichever thread drives the map.
    pub fn pump(self: *Tiles) void {
        if (self.enqueueAsks() == 0) return;
        // The pool may have stood down since the last ask.
        self.start();
    }

    /// The drain half of pump, so a test can look at the queue with no
    /// workers racing it.
    fn enqueueAsks(self: *Tiles) usize {
        self.asks.clearRetainingCapacity();
        self.provider.drain(&self.asks, self.alloc);
        if (self.asks.items.len == 0) return 0;
        self.mu.lock();
        self.queue.appendSlice(self.alloc, self.asks.items) catch {};
        self.mu.unlock();
        return self.asks.items.len;
    }

    /// True while any tile is queued or being composed. The caller waits on
    /// this before closing a composition the workers may still be reading.
    pub fn busy(self: *Tiles) bool {
        self.mu.lock();
        defer self.mu.unlock();
        return self.queue.items.len != 0 or self.in_flight != 0;
    }

    /// Polled rather than waited on a condition variable — Zig 0.16 has no
    /// std.Thread.Condition outside an Io — but the poll is BOUNDED: after
    /// IDLE_EXIT_MS with nothing to do the worker stands down, and the next
    /// pump spawns the pool again. 1 ms while tiles are moving keeps the
    /// fill-in prompt; an idle chart holds no threads at all.
    fn worker(self: *Tiles) void {
        var idle_ms: u32 = 1;
        var idle_total: u32 = 0;
        while (!self.stopping.load(.acquire)) {
            const job = self.take() orelse {
                if (idle_total >= IDLE_EXIT_MS) {
                    // The LAST one out re-checks the queue: an ask that landed
                    // after its final take would otherwise sit unserved, and a
                    // parked tile that is never answered is a hole in the
                    // chart forever.
                    if (self.alive.fetchSub(1, .acq_rel) == 1 and self.queued()) {
                        _ = self.alive.fetchAdd(1, .acq_rel);
                        idle_ms = 1;
                        idle_total = 0;
                        continue;
                    }
                    return;
                }
                sleepMs(idle_ms);
                idle_total += idle_ms;
                if (idle_ms < 32) idle_ms *= 2;
                continue;
            };
            idle_ms = 1;
            idle_total = 0;
            self.serve(job);
        }
        _ = self.alive.fetchSub(1, .acq_rel);
    }

    fn queued(self: *Tiles) bool {
        self.mu.lock();
        defer self.mu.unlock();
        return self.queue.items.len != 0;
    }

    fn take(self: *Tiles) ?Job {
        self.mu.lock();
        defer self.mu.unlock();
        if (self.queue.items.len == 0) return null;
        // Newest first: a pan leaves stale asks behind it, and the tiles the
        // mariner is looking at now are the ones at the end of the queue.
        const job = self.queue.pop() orelse return null;
        self.in_flight += 1;
        return .{ .ask = job, .turn = self.turn };
    }

    fn serve(self: *Tiles, taken: Job) void {
        const job = taken.ask;
        defer {
            self.mu.lock();
            self.in_flight -= 1;
            self.mu.unlock();
        }
        slow.wait(self);
        var bytes: [*c]u8 = null;
        var len: usize = 0;
        var owned: bool = false;
        var err: cc.tile57_error = undefined;
        // SHARED: composing only reads the compositor, so every worker composes
        // at once. Held exclusively, the four workers served a view's tiles one
        // after another, which is what a zoom waited on.
        const t0 = clock.ticksUs();
        self.engine_mu.lockShared();
        // Under the lock, as the close of a composition is.
        self.mu.lock();
        const compose = self.compose;
        self.mu.unlock();
        if (compose == null) {
            self.engine_mu.unlockShared();
            self.provider.respond(job.id, "", .failed);
            return;
        }
        const t1 = clock.ticksUs();
        const st = cc.tile57_compose_tile_at_step(compose, job.variant, job.z, job.x, job.y, &bytes, &len, &owned, &err);
        const t2 = clock.ticksUs();
        self.engine_mu.unlockShared();
        stats.add(t1 - t0, t2 - t1);

        self.made(taken, st == cc.TILE57_OK);
        if (st != cc.TILE57_OK) {
            self.provider.respond(job.id, "", .failed);
            return;
        }
        defer if (bytes != null) cc.tile57_free(bytes);
        if (bytes == null or len == 0) {
            // No bytes. `owned` says which empty this is: no chart owns the
            // ground (a true empty, safe to remember) against a chart that
            // owns it but produced nothing, which is transient while its bake
            // finishes. Remembering the second one as empty leaves a hole
            // that never fills, so it is reported as a failure — cacheable
            // too, but the tile is asked for again after an eviction.
            if (owned) self.noteBare(taken);
            self.provider.respond(job.id, "", if (owned) .failed else .empty);
            return;
        }
        self.provider.respond(job.id, bytes[0..len], .ok);
    }
};

// ---- tests -----------------------------------------------------------------

test "tiles: an ask with no composition is answered, not dropped" {
    // A parked tile that is never answered is a hole in the chart forever, so
    // even the degenerate case has to produce an answer.
    var engine_mu: RwLock = .{};
    var t = Tiles.init(std.testing.allocator, &engine_mu);
    defer t.deinit();

    const src = t.provider.source();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const id = ct.coord.TileId{ .z = 5, .x = 9, .y = 12 };
    try std.testing.expect(src.fetch(src.ptr, arena.allocator(), id) == .not_ready);

    _ = t.enqueueAsks();
    const job = t.take() orelse return error.NothingQueued;
    t.serve(job);
    try std.testing.expect(src.fetch(src.ptr, arena.allocator(), id) == .failed);
}

test "tiles: a new composition forgets each ask, and the next one is new" {
    var engine_mu: RwLock = .{};
    var t = Tiles.init(std.testing.allocator, &engine_mu);
    defer t.deinit();

    const src = t.provider.source();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const held = ct.coord.TileId{ .z = 5, .x = 9, .y = 12 };
    const queued = ct.coord.TileId{ .z = 5, .x = 9, .y = 13 };
    try std.testing.expect(src.fetch(src.ptr, arena.allocator(), held) == .not_ready);
    _ = t.enqueueAsks();
    const job = t.take() orelse return error.NothingQueued;
    try std.testing.expect(src.fetch(src.ptr, arena.allocator(), queued) == .not_ready);
    _ = t.enqueueAsks();

    t.forget();
    try std.testing.expectEqual(@as(usize, 0), t.queue.items.len);
    try std.testing.expect(job.turn != t.turn);
    t.serve(job); // the answer of before, late
    try std.testing.expect(src.fetch(src.ptr, arena.allocator(), held) == .not_ready);
    try std.testing.expectEqual(@as(usize, 1), t.enqueueAsks());
}

test "tiles: pump moves every ask onto the queue" {
    var engine_mu: RwLock = .{};
    var t = Tiles.init(std.testing.allocator, &engine_mu);
    defer t.deinit();

    const src = t.provider.source();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    for (0..3) |i| {
        const id = ct.coord.TileId{ .z = 6, .x = @intCast(i), .y = 1 };
        try std.testing.expect(src.fetch(src.ptr, arena.allocator(), id) == .not_ready);
    }
    _ = t.enqueueAsks();
    try std.testing.expectEqual(@as(usize, 3), t.queue.items.len);
    try std.testing.expect(t.busy());
}

test "tiles: a tile that the engine could not make is a hole until it comes" {
    var engine_mu: RwLock = .{};
    var t = Tiles.init(std.testing.allocator, &engine_mu);
    defer t.deinit();
    const all: Box = .{ .x0 = 0, .y0 = 0, .x1 = 1, .y1 = 1 };
    const east: Box = .{ .x0 = 0.5, .y0 = 0, .x1 = 1, .y1 = 1 };
    const job: Tiles.Job = .{ .ask = .{ .id = 1, .z = 4, .x = 3, .y = 5 }, .turn = 0 };
    try std.testing.expect(!t.holeIn(all, 4, 14, 0));
    t.made(job, false);
    t.made(job, false);
    try std.testing.expect(t.holeIn(all, 4, 14, 0) and !t.holeIn(east, 4, 14, 0));
    try std.testing.expect(!t.holeIn(all, 7, 14, 0) and t.holeIn(all, 7, 4, 0));
    // At another scale the tile has other charts.
    try std.testing.expect(!t.holeIn(all, 4, 14, 1));
    var other = job;
    other.ask.variant = 1;
    t.made(other, true);
    try std.testing.expect(t.holeIn(all, 4, 14, 0));
    t.made(job, true);
    try std.testing.expect(!t.holeIn(all, 4, 14, 0));
    // Another library: its tiles are all new.
    t.made(job, false);
    t.forget();
    try std.testing.expect(!t.holeIn(all, 4, 14, 0));
    // A late answer about the charts of before makes no hole here, and removes none.
    t.made(job, false);
    try std.testing.expect(!t.holeIn(all, 4, 14, 0) and t.failed() == 2);
    var next = job;
    next.turn = 1;
    t.made(next, false);
    t.made(job, true);
    try std.testing.expect(t.holeIn(all, 4, 14, 0));
    t.made(next, true);
    try std.testing.expect(!t.holeIn(all, 4, 14, 0));
    // The same for one without a byte.
    t.noteBare(job);
    try std.testing.expect(!t.bareAt(4, 3, 5, 0));
    t.noteBare(next);
    try std.testing.expect(t.bareAt(4, 3, 5, 0) and !t.bareAt(4, 3, 5, 1));
    // Asked again, the same tile fails, or it has bytes that the map may not read.
    t.made(next, false);
    try std.testing.expect(!t.bareAt(4, 3, 5, 0) and t.holeIn(all, 4, 14, 0));
    t.made(next, true);
    t.noteBare(next);
    t.made(next, true);
    try std.testing.expect(!t.bareAt(4, 3, 5, 0));
    t.noteBare(next);
    t.forget();
    try std.testing.expect(!t.bareAt(4, 3, 5, 0));
}

test "tiles: the step of the scale waits for nobody while the library is exchanged" {
    var engine_mu: RwLock = .{};
    var t = Tiles.init(std.testing.allocator, &engine_mu);
    defer t.deinit();
    try std.testing.expectEqual(@as(u4, 0), t.stepAt(38.97, 12));
    t.step.raw = 7;
    engine_mu.lock();
    try std.testing.expectEqual(@as(u4, 7), Tiles.variant(&t, 38.97, 15));
    engine_mu.unlock();
    // The lock is free again after a look.
    _ = t.stepAt(38.97, 12);
    engine_mu.lock();
    engine_mu.unlock();
}

test "tiles: a pan keeps the charts at the scale where others begin, and a zoom does not" {
    const t = std.testing;
    var s: ScaleLat = .{};
    const limit = @cos(std.math.degreesToRadians(57.0));
    const wide = struct {
        fn wide(edge: f64, lat: f64) bool {
            return ScaleLat.cosine(lat) > edge;
        }
    }.wide;
    // North and south over the limit: the charts stay.
    try t.expect(wide(limit, s.of(56.5, 7)));
    for ([_]f64{ 57.5, 56.8, 58.5, 57.01, 56 }) |lat| try t.expect(wide(limit, s.of(lat, 7)));
    // A zoom takes the scale of its own place.
    try t.expectEqual(@as(f64, 57.5), s.of(57.5, 7.1));
    try t.expectEqual(@as(f64, 57.5), s.of(56.9, 7.1));
    // A long way changes them one time, and the way back does not at the same place.
    try t.expectEqual(@as(f64, 62), s.of(62, 7.1));
    try t.expectEqual(@as(f64, 62), s.of(60.5, 7.1));
    try t.expectEqual(@as(f64, 50), s.of(50, 7.1));
    // South of the equator, and over it.
    try t.expectEqual(@as(f64, 2), s.of(2, 3));
    try t.expectEqual(@as(f64, 2), s.of(-3, 3));
}

test "tiles: an ask has the step of its view" {
    var engine_mu: RwLock = .{};
    var t = Tiles.init(std.testing.allocator, &engine_mu);
    defer t.deinit();
    const src = t.provider.source();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    for ([_]u4{ 3, 4 }) |step| {
        try std.testing.expect(src.fetch(src.ptr, arena.allocator(), .{ .z = 5, .x = 9, .y = 12, .variant = step }) == .not_ready);
    }
    try std.testing.expectEqual(@as(usize, 2), t.enqueueAsks());
    try std.testing.expectEqual(@as(u4, 4), t.take().?.ask.variant);
    try std.testing.expectEqual(@as(u4, 3), t.take().?.ask.variant);
    t.in_flight = 0;
}
