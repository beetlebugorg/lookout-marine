//! One bake, running on a thread of its own.
//!
//! tile57 does the work in three phases: the cells, then the sheets, then the
//! lift out of an archive. What is here is the thread, the phase split, the
//! cancel and the counters a shell polls.
//!
//! THE SHELL POLLS. No callback crosses back out. A bake worker is not an
//! attached JVM thread and must not become one to move a progress bar, and a
//! callback into Swift or C++ from a tile57 worker would need the same care for
//! the same reason. A poll is one atomic read. The NOAA service's prepare
//! passes a wake that only posts, so its owner polls when the count moves.
//!
//! `src/shell/bake.zig` decides the ORDER and the output paths. This runs what
//! it decided.

const std = @import("std");
const background = @import("background.zig");

const cc = @import("c.zig").c;
const rules = @import("shell/bake.zig");
const sleepMs = @import("lock.zig").sleepMs;
const clock = @import("clock.zig");
const noaajob = @import("noaajob.zig");
const encunpack = @import("encunpack.zig");
const library = @import("library.zig");

/// Called as the count moves, at most every `rules.post_ms`, and once when the
/// job ends. From a tile57 worker or the job's own thread. It posts and
/// returns.
pub const WakeFn = *const fn (user: ?*anyopaque) callconv(.c) void;

pub const Job = struct {
    gpa: std.mem.Allocator,
    thread: ?std.Thread = null,

    cancelled: std.atomic.Value(bool) = .init(false),
    running: std.atomic.Value(bool) = .init(true),
    ok: std.atomic.Value(bool) = .init(false),
    done: std.atomic.Value(u32) = .init(0),
    baked: std.atomic.Value(u32) = .init(0),
    /// The chart written most recently, as 1 + its index in `outs`. Zero until
    /// the first one lands. tile57 names it on the worker that wrote it, and
    /// `outs` never moves after the job starts, so the index is all that
    /// crosses between the threads.
    last_out: std.atomic.Value(u32) = .init(0),
    /// Why a phase stopped, as tile57 said it. Written by the job's own thread
    /// before `running` clears, and read after it, so the release on `running`
    /// is what publishes it.
    why: [cc.TILE57_ERROR_MSG_MAX]u8 = @splat(0),

    /// Where the phase now running starts in the job. tile57 counts from zero
    /// each phase; the mariner is watching one job.
    phase_offset: u32 = 0,
    total: u32 = 0,

    /// The folder, or the archive when `archive` is set.
    source: [:0]u8,
    /// Kind-contiguous: the cells, then the sheets, then the lifts.
    ins: [][:0]u8,
    outs: [][:0]u8,
    cells: usize,
    sheets: usize,
    lifts: usize,
    archive: bool,

    /// The workers of the job, and how many of them wait for a hand on the
    /// chart (`rest`).
    workers: u32 = 1,
    resting: std.atomic.Value(u32) = .init(0),

    /// Null for a shell's bake, which polls on a timer of its own.
    wake: ?WakeFn = null,
    wake_user: ?*anyopaque = null,
    /// The bytes of source before each item, with the sum at the end. Empty
    /// until `weighed`, and for good when there is no memory for it.
    before: []u64 = &.{},
    weighed: std.atomic.Value(bool) = .init(false),
    /// The bytes of source of the items that are done. The count of the done
    /// ones cannot say it: a small chart that began later is done first.
    made: std.atomic.Value(u64) = .init(0),
    began_ms: i64 = 0,
    /// When the last item was done, in monotonic milliseconds.
    moved_ms: std.atomic.Value(i64) = .init(0),
    /// When the count last woke the owner, in monotonic milliseconds.
    woke_ms: std.atomic.Value(i64) = .init(0),

    /// Take the paths and start the thread. The job owns every string from
    /// here. Null when the thread cannot be spawned, and the strings are freed.
    pub fn start(
        gpa: std.mem.Allocator,
        source: [:0]u8,
        ins: [][:0]u8,
        outs: [][:0]u8,
        cells: usize,
        sheets: usize,
        lifts: usize,
        archive: bool,
    ) ?*Job {
        return startWaking(gpa, source, ins, outs, cells, sheets, lifts, archive, null, null);
    }

    /// `start`, calling `wake` with `user` as the count moves and when the job
    /// ends.
    pub fn startWaking(
        gpa: std.mem.Allocator,
        source: [:0]u8,
        ins: [][:0]u8,
        outs: [][:0]u8,
        cells: usize,
        sheets: usize,
        lifts: usize,
        archive: bool,
        wake: ?WakeFn,
        user: ?*anyopaque,
    ) ?*Job {
        const self = gpa.create(Job) catch {
            freeAll(gpa, source, ins, outs);
            return null;
        };
        self.* = .{
            .gpa = gpa,
            .source = source,
            .ins = ins,
            .outs = outs,
            .cells = cells,
            .sheets = sheets,
            .lifts = lifts,
            .archive = archive,
            .total = @intCast(ins.len),
            .wake = wake,
            .wake_user = user,
        };
        self.thread = std.Thread.spawn(.{}, run, .{self}) catch {
            self.free();
            return null;
        };
        return self;
    }

    /// Stop at the next chart boundary. tile57 checks between charts, so a
    /// cancel lands within about one cell's bake time.
    pub fn cancel(self: *Job) void {
        self.cancelled.store(true, .release);
    }

    pub fn isRunning(self: *const Job) bool {
        return self.running.load(.acquire);
    }

    /// How far along, for a progress bar. Read from any thread.
    pub fn poll(self: *const Job) Progress {
        var p = Progress{
            .done = self.done.load(.acquire),
            .total = self.total,
            .baked = self.baked.load(.acquire),
            .ok = @intFromBool(self.ok.load(.acquire)),
            .running = @intFromBool(self.running.load(.acquire)),
            .chart = @splat(0),
            .why = self.why,
            .left_s = self.leftS(),
        };
        const last = self.last_out.load(.acquire);
        if (last > 0 and last <= self.outs.len) {
            const name = rules.chartName(self.outs[last - 1]);
            const n = @min(name.len, p.chart.len - 1);
            @memcpy(p.chart[0..n], name[0..n]);
        }
        return p;
    }

    /// The seconds that are left, or -1. The first items say little.
    fn leftS(self: *const Job) i32 {
        if (!self.weighed.load(.acquire) or !self.isRunning()) return -1;
        const done = self.done.load(.acquire);
        if (done < 3) return -1;
        const moved = self.moved_ms.load(.acquire);
        const s = rules.secondsLeft(moved - self.began_ms, self.made.load(.acquire), self.before[self.total]) orelse return -1;
        const still = rules.stillLeft(s, clock.ticksMs() - moved, @divFloor(moved - self.began_ms, done)) orelse return -1;
        return @intCast(still);
    }

    /// All items before `n` are done, also one that failed and has no label.
    fn madeTo(self: *Job, n: usize) void {
        if (self.weighed.load(.acquire)) self.made.store(self.before[@min(n, self.before.len - 1)], .release);
    }

    /// Weigh the items for `leftS`. An item with no size counts for nothing.
    fn weigh(self: *Job) void {
        const sums = self.gpa.alloc(u64, self.ins.len + 1) catch return;
        var arena: std.heap.ArenaAllocator = .init(self.gpa);
        defer arena.deinit();
        const sizes: std.StringHashMapUnmanaged(u64) = if (self.archive) zipSizes(arena.allocator(), self.source) else .empty;
        var io_threaded: std.Io.Threaded = .init_single_threaded;
        const io = io_threaded.io();
        var sum: u64 = 0;
        for (self.ins, 0..) |name, i| {
            sums[i] = sum;
            const size = if (self.archive)
                sizes.get(name) orelse 0
            else if (std.Io.Dir.cwd().statFile(io, name, .{})) |st| st.size else |_| 0;
            // A lift copies the bytes, and makes nothing of them.
            sum += if (i >= self.cells + self.sheets) size / 16 else size;
        }
        sums[self.ins.len] = sum;
        self.before = sums;
        self.began_ms = clock.ticksMs();
        self.weighed.store(true, .release);
    }

    fn zipSizes(a: std.mem.Allocator, source: [:0]const u8) std.StringHashMapUnmanaged(u64) {
        var map: std.StringHashMapUnmanaged(u64) = .empty;
        var out: [*c]u8 = null;
        var len: usize = 0;
        if (cc.tile57_zip_list(source.ptr, &out, &len, null) != cc.TILE57_OK or out == null) return map;
        defer cc.tile57_free(out);
        const Entry = struct { name: []const u8, size: u64 };
        const list = std.json.parseFromSliceLeaky([]Entry, a, out[0..len], .{ .ignore_unknown_fields = true, .allocate = .alloc_always }) catch return map;
        for (list) |e| map.put(a, e.name, e.size) catch return map;
        return map;
    }

    /// Join the worker and free the job. Cancel first, or this blocks for about
    /// one chart's bake time.
    pub fn free(self: *Job) void {
        if (self.thread) |th| th.join();
        const gpa = self.gpa;
        freeAll(gpa, self.source, self.ins, self.outs);
        if (self.before.len > 0) gpa.free(self.before);
        gpa.destroy(self);
    }

    fn freeAll(gpa: std.mem.Allocator, source: [:0]u8, ins: [][:0]u8, outs: [][:0]u8) void {
        for (ins) |s| gpa.free(s);
        for (outs) |s| gpa.free(s);
        gpa.free(ins);
        gpa.free(outs);
        gpa.free(source);
    }

    fn run(self: *Job) void {
        // The picture of the charts that are ready goes first.
        background.enter();
        const cpus: u32 = @intCast(std.Thread.getCpuCount() catch 4);
        const workers = rules.workers(cpus);
        self.workers = workers;

        // The job's end wakes the owner, after `running` clears.
        defer if (self.wake) |w| w(self.wake_user);
        self.weigh();
        const ins_c = self.gpa.alloc([*c]const u8, self.ins.len) catch {
            self.running.store(false, .release);
            return;
        };
        defer self.gpa.free(ins_c);
        const outs_c = self.gpa.alloc([*c]const u8, self.outs.len) catch {
            self.running.store(false, .release);
            return;
        };
        defer self.gpa.free(outs_c);
        for (self.ins, ins_c) |s, *dst| dst.* = s.ptr;
        for (self.outs, outs_c) |s, *dst| dst.* = s.ptr;

        var st: cc.tile57_status = cc.TILE57_OK;
        var err: cc.tile57_error = undefined;
        var total: u32 = 0;

        // A cell is parsed and portrayed from the survey; a sheet is decoded
        // and warped from a picture; imagery that is already a chart is only
        // lifted out of the archive. Three calls, one count.
        if (self.cells > 0 and !self.cancelled.load(.acquire)) {
            self.phase_offset = 0;
            var n: u32 = 0;
            st = if (self.archive)
                cc.tile57_bake_zip_charts(self.source.ptr, ins_c.ptr, outs_c.ptr, self.cells, workers, progress, label, self, &n, &err)
            else
                cc.tile57_bake_files(ins_c.ptr, outs_c.ptr, self.cells, workers, progress, label, self, &n, &err);
            total += n;
        }
        if (st == cc.TILE57_OK and self.sheets > 0 and !self.cancelled.load(.acquire)) {
            self.phase_offset = @intCast(self.cells);
            self.madeTo(self.phase_offset);
            const off = self.cells;
            var n: u32 = 0;
            st = if (self.archive)
                cc.tile57_bake_zip_rasters(self.source.ptr, ins_c.ptr + off, outs_c.ptr + off, self.sheets, workers, progress, label, self, &n, &err)
            else
                cc.tile57_bake_rasters(ins_c.ptr + off, outs_c.ptr + off, self.sheets, workers, progress, label, self, &n, &err);
            total += n;
        }
        // A lift only comes out of an archive. Loose files are already where
        // the engine can read them.
        if (st == cc.TILE57_OK and self.archive and self.lifts > 0 and !self.cancelled.load(.acquire)) {
            self.phase_offset = @intCast(self.cells + self.sheets);
            self.madeTo(self.phase_offset);
            const off = self.cells + self.sheets;
            // One thread lifts them all, so there is no half that could wait.
            self.workers = 1;
            var n: u32 = 0;
            if (self.companions(ins_c[off..])) {
                st = cc.tile57_zip_extract(self.source.ptr, ins_c.ptr + off, outs_c.ptr + off, self.lifts, progress, self, &n, &err);
            } else |e| {
                st = cc.TILE57_ERR_IO;
                err.message = @splat(0);
                _ = std.fmt.bufPrint(&err.message, "the files of a chart did not come out of the archive: {s}", .{@errorName(e)}) catch {};
            }
            total += n;
        }

        self.baked.store(total, .release);
        // What tile57 said, so a shell that has nothing to show can say why
        // rather than only that. Written before `running` clears.
        if (st != cc.TILE57_OK) self.why = err.message;
        // A cancelled bake is not a failure: whatever landed is a usable
        // library.
        self.ok.store(st == cc.TILE57_OK, .release);
        self.running.store(false, .release);
    }

    // ---- a chart that comes out whole --------------------------------------------

    /// Takes what goes with each `.000` among the lifts out of the archive: its
    /// updates, its texts, and its pictures. The chart draws from its own file then,
    /// with these beside it.
    ///
    /// The `.000` comes after them, and only when each of its updates is there. So a
    /// chart on the disk never lacks an update because the work ended in the middle,
    /// or because the update is damaged. `ins` has the names of the lifts, and a
    /// chart that has to stay in the archive loses its name there.
    fn companions(self: *Job, ins: [][*c]const u8) !void {
        var arena: std.heap.ArenaAllocator = .init(self.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        const first = self.cells + self.sheets;
        const charts = self.ins[first..][0..ins.len];
        const outs = self.outs[first..][0..ins.len];
        for (charts) |c| {
            if (isBase(c)) break;
        } else return;

        // The files of the archive by their folder, and the updates by their chart.
        var folders: std.StringHashMapUnmanaged(std.ArrayList([]const u8)) = .empty;
        var updates: std.StringHashMapUnmanaged(std.ArrayList([]const u8)) = .empty;
        const sizes = zipSizes(a, self.source);
        var it = sizes.keyIterator();
        while (it.next()) |k| {
            const name = k.*;
            if (isBase(name) or isOwnChart(name)) continue;
            const slot = try folders.getOrPutValue(a, std.fs.path.dirname(name) orelse "", .empty);
            try slot.value_ptr.append(a, name);
            if (!isUpdate(name)) continue;
            const own = try updates.getOrPutValue(a, try library.family(a, name), .empty);
            try own.value_ptr.append(a, name);
        }

        const Need = struct { out: [:0]const u8, chart: usize };
        var needs: std.ArrayList(Need) = .empty;
        var names: std.ArrayList([*c]const u8) = .empty;
        var places: std.ArrayList([*c]const u8) = .empty;
        var taken: std.StringHashMapUnmanaged(void) = .empty;
        for (charts, outs, 0..) |c, out, i| {
            if (!isBase(c)) continue;
            const folder = std.fs.path.dirname(c) orelse "";
            const to = std.fs.path.dirname(out) orelse ".";
            try dropUpdates(to, stemOf(out));
            const near: []const []const u8 = if (folders.get(folder)) |l| l.items else &.{};
            const own: []const []const u8 = if (updates.get(try library.family(a, c))) |l| l.items else &.{};
            for ([_][]const []const u8{ near, own }, [_]bool{ false, true }) |list, needed| for (list) |name| {
                const from = std.fs.path.dirname(name) orelse "";
                // An update in a numbered folder beside the one of the chart.
                const place = if (std.mem.eql(u8, from, folder)) to else try std.fs.path.join(a, &.{ std.fs.path.dirname(to) orelse ".", std.fs.path.basename(from) });
                const file = try std.fs.path.joinZ(a, &.{ place, std.fs.path.basename(name) });
                if (needed) try needs.append(a, .{ .out = file, .chart = i });
                if ((try taken.getOrPut(a, file)).found_existing) continue;
                try encunpack.makeDir(place);
                try names.append(a, (try a.dupeSentinel(u8, name, 0)).ptr);
                try places.append(a, file.ptr);
            };
        }
        if (names.items.len == 0) return;
        var n: u32 = 0;
        var err: cc.tile57_error = undefined;
        if (cc.tile57_zip_extract(self.source.ptr, names.items.ptr, places.items.ptr, names.items.len, companionDone, self, &n, &err) != cc.TILE57_OK) return error.Archive;
        const io = std.Io.Threaded.global_single_threaded.io();
        for (needs.items) |x| std.Io.Dir.cwd().access(io, x.out, .{}) catch {
            ins[x.chart] = "";
        };
    }

    fn stemOf(path: []const u8) []const u8 {
        return std.fs.path.stem(path);
    }

    fn isBase(name: []const u8) bool {
        return std.mem.eql(u8, std.fs.path.extension(name), ".000");
    }

    fn isUpdate(name: []const u8) bool {
        const ext = std.fs.path.extension(name);
        if (ext.len != 4 or isBase(name)) return false;
        for (ext[1..]) |c| if (!std.ascii.isDigit(c)) return false;
        return true;
    }

    /// A chart or a picture that has a place of its own among the items of a job.
    fn isOwnChart(name: []const u8) bool {
        for ([_][]const u8{ ".kap", ".bsb", ".pmtiles", ".mbtiles", ".zip" }) |ext| {
            if (std.ascii.endsWithIgnoreCase(name, ext)) return true;
        }
        return false;
    }

    /// Deletes the updates that an earlier archive left for the chart `stem`. They
    /// do not go with another edition.
    fn dropUpdates(folder: []const u8, stem: []const u8) !void {
        const io = std.Io.Threaded.global_single_threaded.io();
        var dir = std.Io.Dir.cwd().openDir(io, folder, .{ .iterate = true }) catch return;
        defer dir.close(io);
        var it = dir.iterate();
        while (try it.next(io)) |e| {
            if (!std.mem.eql(u8, stemOf(e.name), stem)) continue;
            if (isUpdate(e.name) or isBase(e.name)) dir.deleteFile(io, e.name) catch {};
        }
    }

    /// The files beside the charts are small, so they are an eighth of the way.
    fn companionDone(ctx: ?*anyopaque, done: u32, total: u32) callconv(.c) bool {
        const self: *Job = @ptrCast(@alignCast(ctx orelse return false));
        const part: u32 = @intCast(@as(u64, done) * self.lifts / (8 * @as(u64, @max(1, total))));
        if (self.done.fetchMax(self.phase_offset + part, .acq_rel) < self.phase_offset + part) self.moved_ms.store(clock.ticksMs(), .release);
        self.wakeOwner();
        return !self.cancelled.load(.acquire);
    }

    /// tile57's per-chart callback, on its worker threads. False stops the run.
    ///
    /// The highest count wins rather than the last one to arrive. Several
    /// workers report at once, and two stores can land out of the order the
    /// charts finished in, which walked the progress bar backwards.
    fn progress(ctx: ?*anyopaque, done: u32, total: u32) callconv(.c) bool {
        const self: *Job = @ptrCast(@alignCast(ctx orelse return false));
        if (self.done.fetchMax(self.phase_offset + done, .acq_rel) < self.phase_offset + done) self.moved_ms.store(clock.ticksMs(), .release);
        // A lift has no label, and one thread does them in their order.
        if (self.phase_offset >= self.cells + self.sheets) self.madeTo(self.phase_offset + done);
        self.wakeOwner();
        self.rest(self.phase_offset + total);
        return !self.cancelled.load(.acquire);
    }

    /// Keeps the calling worker here while a hand moves the chart, at most half
    /// of the workers. `end` is the count at the end of the phase. With no
    /// chart left to take nobody waits, so the job ends as soon as it can.
    fn rest(self: *Job, end: u32) void {
        const before = self.resting.fetchAdd(1, .acq_rel);
        defer _ = self.resting.fetchSub(1, .acq_rel);
        while (background.wantsRest(before, self.workers) and self.left(end) and !self.cancelled.load(.acquire)) sleepMs(50);
    }

    /// True when a chart is left that no worker has. Each worker holds one at most.
    fn left(self: *const Job, end: u32) bool {
        return self.done.load(.acquire) + self.workers < end;
    }

    /// Wake the owner for a moved count, at most every `rules.post_ms`.
    /// Several workers report at once, so one of them wins each slot.
    fn wakeOwner(self: *Job) void {
        const w = self.wake orelse return;
        const now = clock.ticksMs();
        const last = self.woke_ms.load(.acquire);
        if (now - last < rules.post_ms) return;
        if (self.woke_ms.cmpxchgStrong(last, now, .acq_rel, .acquire) != null) return;
        w(self.wake_user);
    }

    /// tile57's per-chart LABEL callback: which chart of the phase was just
    /// written. Also on a worker thread.
    fn label(ctx: ?*anyopaque, index: u32) callconv(.c) void {
        const self: *Job = @ptrCast(@alignCast(ctx orelse return));
        const i = self.phase_offset + index;
        self.last_out.store(i + 1, .release);
        if (self.weighed.load(.acquire) and i < self.total) _ = self.made.fetchAdd(self.before[i + 1] - self.before[i], .acq_rel);
    }
};

// ---- the NOAA service's prepare -------------------------------------------------

fn jobOf(p: *anyopaque) *Job {
    return @ptrCast(@alignCast(p));
}

fn bakeStart(
    alloc: std.mem.Allocator,
    source: [:0]u8,
    ins: [][:0]u8,
    outs: [][:0]u8,
    cells: usize,
    sheets: usize,
    lifts: usize,
    archive: bool,
    wake: ?noaajob.WakeFn,
    user: ?*anyopaque,
) ?*anyopaque {
    return Job.startWaking(alloc, source, ins, outs, cells, sheets, lifts, archive, wake, user);
}

fn bakePoll(p: *anyopaque) noaajob.BakeState {
    const x = jobOf(p).poll();
    var st = noaajob.BakeState{
        .done = x.done,
        .baked = x.baked,
        .ok = x.ok != 0,
        .running = x.running != 0,
        .left_s = x.left_s,
    };
    const why = std.mem.sliceTo(&x.why, 0);
    const n = @min(why.len, st.why.len - 1);
    @memcpy(st.why[0..n], why[0..n]);
    return st;
}

fn bakeCancel(p: *anyopaque) void {
    jobOf(p).cancel();
}

fn bakeIns(p: *anyopaque) []const [:0]const u8 {
    return jobOf(p).ins;
}

fn bakeFree(p: *anyopaque) void {
    jobOf(p).free();
}

/// The bake the NOAA service prepares a download with, the one
/// lookout_bake_start runs.
pub const noaa_baker = noaajob.Baker{
    .start = bakeStart,
    .poll = bakePoll,
    .cancel = bakeCancel,
    .ins = bakeIns,
    .free = bakeFree,
};

/// How well the engine reads the chart at the `.000` in `path`. It is whole with no record
/// missing, and with each update that is beside it or has to be there.
pub fn reads(path: [*:0]const u8) encunpack.Reads {
    var out: ?[*]u8 = null;
    var len: usize = 0;
    var err: cc.tile57_error = undefined;
    if (cc.tile57_enc_report(path, @ptrCast(&out), &len, &err) != cc.TILE57_OK) return .not;
    const text = out orelse return .not;
    defer cc.tile57_free(text);
    if (std.mem.startsWith(u8, text[0..len], "{\"complete\":true")) return .whole;
    return if (std.mem.indexOf(u8, text[0..len], "\"lost\":[]") != null) .part else .not;
}

/// How far a bake has got. A snapshot: every field is read in one call.
pub const Progress = extern struct {
    done: u32,
    total: u32,
    /// How many charts landed. Less than `done` when one refused.
    baked: u32,
    /// 1 when every phase returned TILE57_OK. A cancel leaves this 1.
    ok: c_int,
    /// 1 while the worker is still going.
    running: c_int,
    /// The chart written most recently, with no extension. Empty until the
    /// first one lands, and through the lift, which reports no name. A bake
    /// runs several charts at once, so this is one of the few in flight rather
    /// than the one `done` counts to.
    chart: [64]u8,
    /// Why a phase stopped, as tile57 said it. Empty while `ok` is 1, and
    /// empty for a failure tile57 gave no detail for.
    why: [cc.TILE57_ERROR_MSG_MAX]u8,
    /// About how many seconds are left, by the size of the files, or -1 when
    /// nobody can tell: before the third chart, and once the worker stopped.
    left_s: i32,
};

// ---- tests ---------------------------------------------------------------------

const t = std.testing;

/// A job over `n` paths with no phase counts, so no tile57 call runs. What is
/// under test is the thread, the counters and the free.
fn emptyJob(n: usize) !*Job {
    const gpa = t.allocator;
    const ins = try gpa.alloc([:0]u8, n);
    const outs = try gpa.alloc([:0]u8, n);
    for (ins, outs, 0..) |*i, *o, k| {
        i.* = try std.fmt.allocPrintSentinel(gpa, "/in/{d}", .{k}, 0);
        o.* = try std.fmt.allocPrintSentinel(gpa, "/out/{d}", .{k}, 0);
    }
    const src = try gpa.dupeSentinel(u8, "/source", 0);
    return Job.start(gpa, src, ins, outs, 0, 0, 0, false).?;
}

/// Wait for the worker to finish.
fn settle(job: *Job) void {
    for (0..2000) |_| {
        if (!job.isRunning()) return;
        sleepMs(1);
    }
}

test "a job runs on its own thread and reports when it is done" {
    const job = try emptyJob(3);
    defer job.free();
    settle(job);

    const p = job.poll();
    try t.expectEqual(@as(u32, 3), p.total);
    try t.expectEqual(@as(c_int, 0), p.running);
    // No phase to run, so nothing was baked and nothing failed.
    try t.expectEqual(@as(u32, 0), p.baked);
    try t.expectEqual(@as(c_int, 1), p.ok);
}

// The name a shell puts in its import panel.
test "the chart a poll names is the one written last" {
    const job = try namedJob();
    defer job.free();
    settle(job);

    // Nothing has been written, so there is no name to say.
    try t.expectEqualStrings("", std.mem.sliceTo(&job.poll().chart, 0));

    // tile57 counts from zero in each phase; the offset is the job's, so the
    // second chart of the second phase is the third of the run.
    job.phase_offset = 1;
    Job.label(job, 1);
    try t.expectEqualStrings("US5MD1MC", std.mem.sliceTo(&job.poll().chart, 0));

    Job.label(job, 0);
    try t.expectEqualStrings("US4MD11M", std.mem.sliceTo(&job.poll().chart, 0));
}

// Nothing failed, so there is nothing to say about why.
test "a job that ran no phase says nothing about why" {
    const job = try emptyJob(2);
    defer job.free();
    settle(job);
    const p = job.poll();
    try t.expectEqual(@as(c_int, 1), p.ok);
    try t.expectEqualStrings("", std.mem.sliceTo(&p.why, 0));
}

test "a chart name past the buffer is cut rather than lost" {
    const job = try namedJob();
    defer job.free();
    settle(job);

    job.phase_offset = 0;
    Job.label(job, 0);
    const name = std.mem.sliceTo(&job.poll().chart, 0);
    try t.expectEqual(@as(usize, 63), name.len);
    try t.expect(std.mem.startsWith(u8, name, "aaaa"));
}

/// Three outputs with names to read back: one long enough to be cut, then the
/// two an exchange set writes.
fn namedJob() !*Job {
    const gpa = t.allocator;
    const ins = try gpa.alloc([:0]u8, 3);
    const outs = try gpa.alloc([:0]u8, 3);
    const names = [_][]const u8{ &@as([80]u8, @splat('a')), "US4MD11M", "US5MD1MC" };
    for (ins, outs, names) |*i, *o, name| {
        i.* = try std.fmt.allocPrintSentinel(gpa, "/in/{s}.000", .{name}, 0);
        o.* = try std.fmt.allocPrintSentinel(gpa, "/out/{s}/{s}.pmtiles", .{ name, name }, 0);
    }
    const src = try gpa.dupeSentinel(u8, "/source", 0);
    return Job.start(gpa, src, ins, outs, 0, 0, 0, false).?;
}

test "a cancel is seen, and a cancelled bake is not a failure" {
    const job = try emptyJob(2);
    defer job.free();
    job.cancel();
    settle(job);
    try t.expect(job.cancelled.load(.acquire));
    // Whatever landed before the cancel is a usable library.
    try t.expectEqual(@as(c_int, 1), job.poll().ok);
}

test "a poll is one read, and is the same from any thread" {
    const job = try emptyJob(1);
    defer job.free();
    // Reading while the worker may still be going is what a progress bar does.
    const a = job.poll();
    settle(job);
    const b = job.poll();
    try t.expectEqual(a.total, b.total);
    try t.expectEqual(@as(c_int, 0), b.running);
}

test "no worker waits for a hand when each chart left is in work" {
    const job = try emptyJob(8);
    defer job.free();
    settle(job);
    job.workers = 4;
    _ = Job.progress(job, 3, 8);
    try t.expect(job.left(8));
    _ = Job.progress(job, 4, 8);
    try t.expect(!job.left(8));
}

test "the one thread of a lift never waits for a hand" {
    const job = try emptyJob(6);
    defer job.free();
    settle(job);
    background.handMoved();
    // `run` sets this before a lift. With more workers this thread would wait
    // for others that are not there.
    job.workers = 1;
    const began = clock.ticksMs();
    for (1..7) |i| try t.expect(Job.progress(job, @intCast(i), 6));
    try t.expect(clock.ticksMs() - began < 1000);
    try t.expectEqual(@as(u32, 6), job.poll().done);
}

test "a job with no paths never starts" {
    const gpa = t.allocator;
    const src = try gpa.dupeSentinel(u8, "/source", 0);
    const ins = try gpa.alloc([:0]u8, 0);
    const outs = try gpa.alloc([:0]u8, 0);
    const job = Job.start(gpa, src, ins, outs, 0, 0, 0, false).?;
    defer job.free();
    settle(job);
    try t.expectEqual(@as(u32, 0), job.poll().total);
}

test "a progress report that lands late does not walk the bar backwards" {
    const job = try emptyJob(8);
    defer job.free();
    settle(job);

    // Two workers finish charts 5 and 3. The store for 3 arrives second.
    _ = Job.progress(job, 5, 8);
    try t.expectEqual(@as(u32, 5), job.poll().done);
    _ = Job.progress(job, 3, 8);
    try t.expectEqual(@as(u32, 5), job.poll().done);

    // A later chart still moves it.
    _ = Job.progress(job, 6, 8);
    try t.expectEqual(@as(u32, 6), job.poll().done);
}

test "the time left counts the charts that are done, and not the first ones" {
    const job = try emptyJob(5);
    defer job.free();
    settle(job);

    // One large chart begins first, and the four small ones are done before it.
    const sums = [_]u64{ 0, 1_000_000, 1_010_000, 1_020_000, 1_030_000, 1_040_000 };
    t.allocator.free(job.before);
    job.before = try t.allocator.dupe(u64, &sums);
    job.cells = 5;
    job.began_ms = clock.ticksMs() - 12_000;
    job.running.store(true, .release);
    defer job.running.store(false, .release);
    for ([_]u32{ 1, 2, 3 }, 1..) |i, n| {
        Job.label(job, i);
        _ = Job.progress(job, @intCast(n), 5);
    }
    // 30 kB took 12 s, and 1010 kB are left.
    try t.expect(job.poll().left_s >= 404 and job.poll().left_s <= 410);
    // The next chart takes long. The number only goes down, and then away.
    job.moved_ms.store(job.moved_ms.load(.acquire) - 5000, .release);
    job.began_ms -= 5000;
    try t.expect(job.poll().left_s >= 399 and job.poll().left_s <= 405);
    job.moved_ms.store(job.moved_ms.load(.acquire) - 35_000, .release);
    job.began_ms -= 35_000;
    try t.expectEqual(@as(i32, -1), job.poll().left_s);
    _ = Job.progress(job, 4, 5);
    // One chart failed and has no label. The next phase counts it as done.
    job.madeTo(5);
    try t.expectEqual(@as(i32, 0), job.poll().left_s);
}

test "a hand that never leaves the chart does not stop the files that only come out of an archive" {
    // One thread takes them out. When it waited, no other one went on.
    const gpa = t.allocator;
    const n = 60;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var entries: [n]encunpack.TestEntry = undefined;
    const ins = try gpa.alloc([:0]u8, n);
    const outs = try gpa.alloc([:0]u8, n);
    for (ins, outs, &entries, 0..) |*i, *o, *e, k| {
        i.* = try std.fmt.allocPrintSentinel(gpa, "c{d}.pmtiles", .{k}, 0);
        o.* = try std.fmt.allocPrintSentinel(gpa, ".zig-cache/tmp/{s}/c{d}.pmtiles", .{ tmp.sub_path, k }, 0);
        e.* = .{ .name = i.*, .data = "a chart" };
    }
    const zip = try encunpack.testZip(gpa, &entries);
    defer gpa.free(zip);
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "charts.zip", .data = zip });
    const source = try std.fmt.allocPrintSentinel(gpa, ".zig-cache/tmp/{s}/charts.zip", .{tmp.sub_path}, 0);

    background.handMoved();
    const job = Job.start(gpa, source, ins, outs, 0, 0, n, true).?;
    defer job.free();
    for (0..2000) |_| {
        if (!job.isRunning()) break;
        background.handMoved();
        sleepMs(1);
    }
    const p = job.poll();
    try t.expectEqual(@as(c_int, 0), p.running);
    try t.expectEqual(@as(c_int, 1), p.ok);
    try t.expectEqual(@as(u32, n), p.done);
    try t.expectEqual(@as(u32, n), p.baked);
}

test "a chart reads whole only with all of its bytes and updates" {
    const io = std.testing.io;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const cell = try std.Io.Dir.cwd().readFileAlloc(io, "test/cells/US5OR2XF.000", t.allocator, .limited(1 << 24));
    defer t.allocator.free(cell);
    var buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrintSentinel(&buf, ".zig-cache/tmp/{s}/US5OR2XF.000", .{tmp.sub_path}, 0);
    try t.expectEqual(.not, reads(path));
    try tmp.dir.writeFile(io, .{ .sub_path = "US5OR2XF.000", .data = cell });
    try t.expectEqual(.whole, reads(path));
    // An update with nothing in it.
    try tmp.dir.writeFile(io, .{ .sub_path = "US5OR2XF.001", .data = "" });
    try t.expectEqual(.part, reads(path));
    try tmp.dir.deleteFile(io, "US5OR2XF.001");
    // The base file was cut, near its begin and near its end.
    for ([_]usize{ cell.len / 2, cell.len - 100 }) |n| {
        try tmp.dir.writeFile(io, .{ .sub_path = "US5OR2XF.000", .data = cell[0..n] });
        try t.expect(reads(path) != .whole);
    }
}

test "a chart that draws from its own file comes out of the archive with all of its updates, or not at all" {
    const gpa = t.allocator;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const entries = [_]encunpack.TestEntry{
        .{ .name = "ENC_ROOT/CATALOG.031", .data = "catalog" },
        .{ .name = "ENC_ROOT/US5AAAAA/US5AAAAA.000", .data = "a base" },
        .{ .name = "ENC_ROOT/US5AAAAA/US5AAAAA.001", .data = "a one" },
        .{ .name = "ENC_ROOT/US5AAAAA/NOTE.TXT", .data = "a text" },
        .{ .name = "ENC_ROOT/US5BBBBB/US5BBBBB.000", .data = "b base" },
        .{ .name = "ENC_ROOT/US5BBBBB/US5BBBBB.001", .data = "DAMAGED" },
        .{ .name = "DE/DE5CCCCC/1/0/DE5CCCCC.000", .data = "c base" },
        .{ .name = "DE/DE5CCCCC/1/1/DE5CCCCC.001", .data = "c one" },
        .{ .name = "flat/US5DDDDD.000", .data = "d base" },
        .{ .name = "flat/US5DDDDD.001", .data = "d one" },
        .{ .name = "flat/other.kap", .data = "a sheet" },
    };
    const zip = try encunpack.testZip(gpa, &entries);
    defer gpa.free(zip);
    // The bytes change after the check value was made.
    zip[std.mem.indexOf(u8, zip, "DAMAGED").?] = 'X';
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "charts.zip", .data = zip });
    // An update of another edition from before.
    try tmp.dir.createDirPath(std.testing.io, "out/ENC_ROOT/US5AAAAA");
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "out/ENC_ROOT/US5AAAAA/US5AAAAA.007", .data = "old" });

    const bases = [_]usize{ 1, 4, 6, 8 };
    const ins = try gpa.alloc([:0]u8, bases.len);
    const outs = try gpa.alloc([:0]u8, bases.len);
    for (ins, outs, bases) |*i, *o, k| {
        const name = entries[k].name;
        i.* = try gpa.dupeSentinel(u8, name, 0);
        const own = try std.fmt.allocPrint(gpa, ".zig-cache/tmp/{s}/out", .{tmp.sub_path});
        defer gpa.free(own);
        const out = try rules.outputPath(gpa, own, "charts.zip", .{ .path = name, .name = std.fs.path.basename(name), .band = 5, .work = .lift });
        defer gpa.free(out);
        try encunpack.makeDir(std.fs.path.dirname(out).?);
        o.* = try gpa.dupeSentinel(u8, out, 0);
    }
    const source = try std.fmt.allocPrintSentinel(gpa, ".zig-cache/tmp/{s}/charts.zip", .{tmp.sub_path}, 0);
    const job = Job.start(gpa, source, ins, outs, 0, 0, bases.len, true).?;
    defer job.free();
    settle(job);
    const p = job.poll();
    try t.expectEqual(@as(c_int, 1), p.ok);
    try t.expectEqual(@as(u32, 3), p.baked);
    for ([_]struct { []const u8, bool }{
        .{ "ENC_ROOT/US5AAAAA/US5AAAAA.000", true },
        .{ "ENC_ROOT/US5AAAAA/US5AAAAA.001", true },
        .{ "ENC_ROOT/US5AAAAA/US5AAAAA.007", false },
        .{ "ENC_ROOT/US5AAAAA/NOTE.TXT", true },
        // Its update is damaged.
        .{ "ENC_ROOT/US5BBBBB/US5BBBBB.000", false },
        .{ "DE/DE5CCCCC/1/0/DE5CCCCC.000", true },
        .{ "DE/DE5CCCCC/1/1/DE5CCCCC.001", true },
        .{ "flat/US5DDDDD.000", true },
        .{ "flat/US5DDDDD.001", true },
        .{ "flat/other.kap", false },
    }) |x| {
        var buf: [128]u8 = undefined;
        const there = if (tmp.dir.access(std.testing.io, try std.fmt.bufPrint(&buf, "out/{s}", .{x[0]}), .{})) |_| true else |_| false;
        t.expectEqual(x[1], there) catch |e| {
            std.debug.print("{s}\n", .{x[0]});
            return e;
        };
    }
}
