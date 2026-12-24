//! The charts on this device, and the work that makes a chart of a file from a
//! chart office. Only the chart thread uses it, and it never waits here: `step`
//! looks how far the core is, and says when to look again.
//!
//! A set is a folder, a `.zip`, or one file. The core keeps the list in the
//! settings file and reads each set on a thread of its own. It draws a prepared
//! chart (`.pmtiles`), so `prepare` lets it make one of each cell (`.000`) and
//! each picture (`.kap`). They go into the folder of the app, and the files of
//! the person stay as they are.

const std = @import("std");
const c = @import("c.zig");
const disk = @import("disk.zig");
const answer = @import("answer.zig");
const state = @import("state.zig");
const Allocator = std.mem.Allocator;
const Data = answer.Data;

pub const Library = struct {
    gpa: Allocator,
    io: std.Io,
    answers: *answer.Answers,
    api: *const c.LibraryApi,
    /// The folder of the prepared charts. Null: this library has no charts.
    root: ?[:0]const u8 = null,
    store: ?*c.Store = null,

    /// For the main thread: the sets, the paths for `chart open`, and one dict.
    sets_list: state.List,
    paths_list: state.List,
    progress: state.List,

    // Only the chart thread:
    sets: ?*c.Sets = null,
    bake: ?*c.Bake = null,
    /// The sets that wait for `prepare`, the first one at work. Owned.
    queue: std.ArrayList([:0]u8) = .empty,
    phase: Phase = .idle,
    /// The set was not on the list before.
    fresh: bool = false,
    stopped: bool = false,
    began: i64 = 0,
    last: c.Progress = .{},
    shown: Shown = .{},
    /// The sets changed, and the chart does not know their pictures yet.
    moved: bool = false,

    const Phase = enum {
        idle,
        /// The core reads the set.
        reading,
        working,
        /// The core reads the set again, with the new charts.
        checking,
    };

    /// The state that a screen sees.
    pub const State = enum { idle, reading, working, done, stopped, failed };
    const Shown = struct { state: State = .idle, reason: []const u8 = "" };

    /// The time between two looks.
    const look_ms = 100;

    pub fn open(l: *Library) void {
        l.show(.idle, "");
        const root = l.root orelse return;
        l.sets = l.api.open(l.store orelse return, root);
        l.publish();
    }

    /// Ends the work. A cell that is at work ends first.
    pub fn close(l: *Library) void {
        if (l.bake) |b| {
            l.api.bake_cancel(b);
            l.api.bake_free(b);
        }
        l.bake = null;
        if (l.sets) |s| l.api.close(s);
        l.sets = null;
        for (l.queue.items) |p| l.gpa.free(p);
        l.queue.deinit(l.gpa);
        l.queue = .empty;
        l.phase = .idle;
    }

    /// For the main thread, after the chart thread ended.
    pub fn deinit(l: *Library) void {
        for ([_]*state.List{ &l.sets_list, &l.paths_list, &l.progress }) |x| x.deinit();
    }

    // ---- Actions --------------------------------------------------------------

    pub fn prepare(l: *Library, path: [:0]const u8) void {
        if (l.sets == null) return l.show(.failed, "the app has no folder for its charts");
        for (l.queue.items) |p| if (std.mem.eql(u8, p, path)) return;
        const own = l.gpa.dupeSentinel(u8, path, 0) catch return;
        l.queue.append(l.gpa, own) catch l.gpa.free(own);
    }

    /// The charts that are ready stay.
    pub fn stop(l: *Library) void {
        while (l.queue.items.len > 1) l.gpa.free(l.queue.pop().?);
        if (l.queue.items.len == 0) return;
        l.stopped = true;
        if (l.bake) |b| l.api.bake_cancel(b);
    }

    pub fn add(l: *Library, path: [:0]const u8) void {
        if (l.sets) |s| _ = l.api.add(s, path);
        l.publish();
    }

    pub fn remove(l: *Library, path: [:0]const u8) void {
        const s = l.sets orelse return;
        // The core would write into a set that is gone.
        if (l.queue.items.len > 0 and std.mem.eql(u8, l.queue.items[0], path)) l.stop();
        _ = l.api.remove(s, path);
        l.publish();
    }

    pub fn turn(l: *Library, path: [:0]const u8, on: bool) void {
        if (l.sets) |s| _ = l.api.set_on(s, path, @intFromBool(on));
        l.publish();
    }

    // ---- The work ---------------------------------------------------------------

    /// One look. Gives the milliseconds to the next one, or null when nothing
    /// is at work.
    pub fn step(l: *Library) ?i64 {
        const s = l.sets orelse return null;
        const changed = l.api.changed(s) != 0;
        if (changed) l.publish();
        if (l.queue.items.len > 0) l.advance(s, l.queue.items[0]);
        return if (l.queue.items.len > 0 or l.reads(s)) look_ms else null;
    }

    fn advance(l: *Library, s: *c.Sets, path: [:0]const u8) void {
        switch (l.phase) {
            .idle => {
                l.last = .{};
                l.fresh = l.api.add(s, path) != 0;
                // The files can be other ones by now.
                if (!l.fresh) _ = l.api.rescan(s, path);
                l.phase = .reading;
                l.show(.reading, "");
            },
            .reading => {
                if (l.stopped) return l.finish(s, .stopped, "");
                const set = l.find(s, path) orelse return l.finish(s, .stopped, "");
                if (set.scanned == 0) return;
                var n: usize = 0;
                const files = slice(c.File, l.api.to_prepare(s, path, &n), n);
                if (files.len == 0) return if (set.charts + set.pictures > 0)
                    l.finish(s, .done, "")
                else
                    l.finish(s, .failed, if (set.refused > 0) "the chart could not be read" else "there is no chart in it");
                l.start(path, files) catch |e| return l.finish(s, .failed, switch (e) {
                    error.OutOfMemory => "out of memory",
                    error.Folder => "the app cannot write its charts",
                    error.Start => "the work did not start",
                });
                l.phase = .working;
                l.began = l.clock();
                l.show(.working, "");
            },
            .working => {
                const b = l.bake.?;
                const before = l.last;
                l.api.bake_poll(b, &l.last);
                if (l.last.running != 0) {
                    if (before.done != l.last.done or before.total != l.last.total or !std.mem.eql(u8, &before.chart, &l.last.chart)) l.show(.working, "");
                    return;
                }
                _ = l.api.note_bake(s, path, b);
                l.api.bake_free(b);
                l.bake = null;
                if (l.api.rescan(s, path) == 0) return l.finish(s, .stopped, "");
                l.phase = .checking;
            },
            .checking => {
                const set = l.find(s, path) orelse return l.finish(s, .stopped, "");
                if (set.scanned == 0) return;
                l.publish();
                if (l.stopped) return l.finish(s, .stopped, "");
                if (l.last.ok == 0 or l.last.baked == 0) {
                    const why = std.mem.sliceTo(&l.last.why, 0);
                    return l.finish(s, .failed, if (why.len > 0) why else "the chart could not be read");
                }
                l.finish(s, .done, "");
            },
        }
    }

    fn finish(l: *Library, s: *c.Sets, end: State, why: []const u8) void {
        const path = l.queue.items[0];
        // A file with no chart does not stay on the list.
        if (end == .failed and l.fresh) if (l.find(s, path)) |set| if (set.charts + set.pictures == 0) {
            _ = l.api.remove(s, path);
        };
        l.publish();
        l.show(end, why);
        l.gpa.free(l.queue.orderedRemove(0));
        l.phase = .idle;
        l.stopped = false;
    }

    fn start(l: *Library, path: [:0]const u8, files: []const *const c.File) error{ OutOfMemory, Folder, Start }!void {
        var arena: std.heap.ArenaAllocator = .init(l.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        const archive = std.ascii.endsWithIgnoreCase(path, ".zip");
        const items = try a.alloc(c.BakeItem, files.len);
        for (files, items) |f, *i| i.* = .{
            .path = f.path,
            .name = f.name,
            .band = f.band,
            .work = switch (f.kind) {
                .source => .cell,
                .raster_source => .sheet,
                // A chart that only has to come out of the archive.
                else => .lift,
            },
        };
        l.api.order(items.ptr, items.len);

        var name: [512]u8 = undefined;
        const n = l.api.prepared_name(path, &name, name.len);
        if (n == 0) return error.Folder;
        const dir = try std.fs.path.joinZ(a, &.{ l.root.?, name[0..n] });
        const ins = try a.alloc([*:0]const u8, items.len);
        const outs = try a.alloc([*:0]const u8, items.len);
        var counts: [3]usize = @splat(0);
        var used: usize = 0;
        for (items) |*i| {
            const in = i.path orelse continue;
            var buf: [4096]u8 = undefined;
            const len = l.api.output_path(dir, path, i, &buf, buf.len);
            if (len == 0) continue;
            const out = try a.dupeSentinel(u8, buf[0..len], 0);
            disk.makeFolder(l.io, std.fs.path.dirname(out) orelse dir) catch return error.Folder;
            ins[used] = in;
            outs[used] = out;
            used += 1;
            counts[@intCast(@backingInt(i.work))] += 1;
        }
        if (used == 0) return error.Folder;
        l.bake = l.api.bake_start(path, ins.ptr, outs.ptr, counts[0], counts[1], counts[2], @intFromBool(archive)) orelse return error.Start;
    }

    /// The files of the pictures that are ready, of each set that is on, or of
    /// the set `path` alone.
    pub fn pictures(l: *Library, a: Allocator, path: ?[]const u8) Allocator.Error![]const [:0]const u8 {
        var out: std.ArrayList([:0]const u8) = .empty;
        const s = l.sets orelse return out.items;
        var n: usize = 0;
        for (slice(c.Set, l.api.all(s, &n), n)) |x| {
            const own = x.path orelse continue;
            if (if (path) |p| !std.mem.eql(u8, p, std.mem.span(own)) else x.on == 0) continue;
            var len: usize = 0;
            for (slice(c.File, l.api.files(s, own, &len), len)) |f| {
                const p = std.mem.span(f.path orelse continue);
                // In a zip it has only a name, until it is out of it.
                if (f.kind == .raster and std.fs.path.isAbsolute(p)) try out.append(a, try a.dupeSentinel(u8, p, 0));
            }
        }
        return out.items;
    }

    fn find(l: *Library, s: *c.Sets, path: []const u8) ?*const c.Set {
        var n: usize = 0;
        for (slice(c.Set, l.api.all(s, &n), n)) |x| if (std.mem.eql(u8, std.mem.span(x.path orelse continue), path)) return x;
        return null;
    }

    fn reads(l: *Library, s: *c.Sets) bool {
        var n: usize = 0;
        for (slice(c.Set, l.api.all(s, &n), n)) |x| if (x.scanned == 0) return true;
        return false;
    }

    fn clock(l: *Library) i64 {
        return std.Io.Clock.awake.now(l.io).toMilliseconds();
    }

    // ---- For the main thread --------------------------------------------------

    fn show(l: *Library, s: State, why: []const u8) void {
        l.shown = .{ .state = s, .reason = why };
        l.showProgress() catch {};
        l.answers.changed(.{ .LookoutLibrary = true });
    }

    fn showProgress(l: *Library) Allocator.Error!void {
        var arena: std.heap.ArenaAllocator = .init(l.gpa);
        errdefer arena.deinit();
        const a = arena.allocator();
        const p = &l.last;
        var f: std.ArrayList(Data.Field) = .empty;
        try f.appendSlice(a, &.{
            .{ "state", .{ .text = @tagName(l.shown.state) } },
            .{ "path", .{ .text = try a.dupe(u8, if (l.queue.items.len > 0) l.queue.items[0] else "") } },
            .{ "done", .{ .int = p.done } },
            .{ "total", .{ .int = p.total } },
            .{ "chart", .{ .text = try a.dupe(u8, std.mem.sliceTo(&p.chart, 0)) } },
            .{ "reason", .{ .text = try a.dupe(u8, l.shown.reason) } },
        });
        // The first charts say little: the large ones come first.
        if (l.shown.state == .working and p.done >= 3 and p.total > p.done) {
            const per = @as(f64, @floatFromInt(l.clock() - l.began)) / 1000 / @as(f64, @floatFromInt(p.done));
            try f.append(a, .{ "left", .{ .int = @trunc(per * @as(f64, @floatFromInt(p.total - p.done))) } });
        }
        l.progress.put(arena, try a.dupe(Data, &.{.{ .dict = f.items }}));
    }

    fn publish(l: *Library) void {
        l.moved = true;
        l.publishSets() catch return;
        l.answers.changed(.{ .LookoutLibrary = true });
    }

    fn publishSets(l: *Library) Allocator.Error!void {
        const s = l.sets orelse return;
        {
            var arena: std.heap.ArenaAllocator = .init(l.gpa);
            errdefer arena.deinit();
            const a = arena.allocator();
            var n: usize = 0;
            const all = slice(c.Set, l.api.all(s, &n), n);
            const out = try a.alloc(Data, all.len);
            for (all, out) |x, *o| o.* = .{ .dict = try a.dupe(Data.Field, &.{
                .{ "path", try text(a, x.path) },
                .{ "name", try text(a, x.title) },
                .{ "on", .{ .int = @intFromBool(x.on != 0) } },
                .{ "read", .{ .int = @intFromBool(x.scanned != 0) } },
                .{ "charts", .{ .int = @intCast(x.charts) } },
                .{ "pictures", .{ .int = @intCast(x.pictures) } },
                .{ "unprepared", .{ .int = @intCast(x.to_prepare) } },
                .{ "refused", .{ .int = @intCast(x.refused) } },
                .{ "size", .{ .int = @intCast(x.bytes) } },
            }) };
            l.sets_list.put(arena, out);
        }
        var arena: std.heap.ArenaAllocator = .init(l.gpa);
        errdefer arena.deinit();
        const a = arena.allocator();
        var n: usize = 0;
        const paths: []const c.Text = if (l.api.compose(s, &n)) |p| p[0..n] else &.{};
        const out = try a.alloc(Data, paths.len);
        for (paths, out) |p, *o| o.* = try text(a, p);
        l.paths_list.put(arena, out);
    }

    fn text(a: Allocator, t: c.Text) Allocator.Error!Data {
        return .{ .text = try a.dupe(u8, std.mem.span(t orelse return .{ .text = "" })) };
    }
};

fn slice(comptime T: type, p: c.List(T), n: usize) []const *const T {
    return if (p) |x| x[0..n] else &.{};
}
