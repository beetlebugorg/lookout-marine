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
    /// The place of each of these charts, or nothing for one that opens at once
    boxes_list: state.List,
    progress: state.List,

    // Only the chart thread:
    sets: ?*c.Sets = null,
    bake: ?*c.Bake = null,
    /// The sets that wait for `prepare`, the first one at work. The settings
    /// file has them too, so the next start goes on when this one ends early.
    queue: std.ArrayList(Order) = .empty,
    /// The orders whose files are not there now, such as a stick that is not
    /// in. They only wait in the settings file, for a start that finds them.
    away: std.ArrayList(Order) = .empty,
    phase: Phase = .idle,
    /// The set was not on the list before.
    fresh: bool = false,
    stopped: bool = false,
    last: c.Progress = .{},
    /// How many files of each band the work has. It goes from the wide charts to
    /// the close ones.
    bands: [6]u32 = @splat(0),
    shown: Shown = .{},
    /// The last files that failed, and why, for an app that looked too late.
    /// Owned.
    failures: std.ArrayList(Failure) = .empty,
    /// The sets that a person removed, whose prepared charts still have to go.
    /// Owned.
    gone: std.ArrayList(Gone) = .empty,
    bins: u32 = 0,
    /// The count of the changes of the sets.
    changes: u32 = 0,
    /// The sets changed, and the chart does not know their pictures yet.
    moved: bool = false,

    const Failure = struct { path: [:0]u8, reason: []u8 };
    const failures_max = 32;
    const Order = struct {
        /// Owned.
        path: [:0]u8,
        /// How many times the work began since the last chart that came out of
        /// it. See `begins_max`.
        begins: u8 = 0,
        /// It comes from an earlier run.
        again: bool = false,
    };
    /// A file that ends the app must not do so at each start. So a set whose
    /// work began so often, and made no chart, waits for the person.
    const begins_max = 3;
    /// In the group of the core's list of the sets. One item is "BEGINS PATH".
    const orders_group = "chartsets";
    const orders_key = "ordered";

    const Gone = struct { path: [:0]u8, tries: u32 = 0 };
    /// Windows keeps a folder while the chart has a file of it open.
    const tries_max = 100;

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
        l.sweep(root);
        l.goOn() catch {};
        l.publish();
    }

    /// Takes what an earlier run did not finish.
    fn goOn(l: *Library) Allocator.Error!void {
        const s = l.sets orelse return;
        var n: usize = 0;
        const all = l.api.list(l.store.?, orders_group, orders_key, &n) orelse return;
        for (all[0..n]) |x| {
            const item = std.mem.span(x orelse continue);
            const at = std.mem.findScalar(u8, item, ' ') orelse continue;
            const begins = std.fmt.parseInt(u8, item[0..at], 10) catch continue;
            const path = item[at + 1 ..];
            if (begins >= begins_max) continue;
            // The core goes on with the charts of NOAA by itself.
            if (l.find(s, path)) |set| if (set.managed != 0) continue;
            const own = try l.gpa.dupeSentinel(u8, path, 0);
            errdefer l.gpa.free(own);
            const list = if (disk.exists(l.io, own)) &l.queue else &l.away;
            try list.append(l.gpa, .{ .path = own, .begins = begins, .again = true });
        }
        l.save();
    }

    /// Writes what a person ordered and what is not finished. At once, as the
    /// app can end in the middle.
    fn save(l: *Library) void {
        l.saveOrders() catch {};
    }
    fn saveOrders(l: *Library) Allocator.Error!void {
        const store = l.store orelse return;
        var arena: std.heap.ArenaAllocator = .init(l.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        var out: std.ArrayList([*:0]const u8) = .empty;
        for (l.queue.items, 0..) |o, i| {
            if (i == 0 and l.stopped) continue;
            try out.append(a, try std.fmt.allocPrintSentinel(a, "{d} {s}", .{ o.begins, o.path }, 0));
        }
        for (l.away.items) |o| try out.append(a, try std.fmt.allocPrintSentinel(a, "{d} {s}", .{ o.begins, o.path }, 0));
        l.api.set_list(store, orders_group, orders_key, out.items.ptr, out.items.len);
        l.api.flush(store);
    }

    /// Forgets the order of a file that is away, or of all of them.
    fn forget(l: *Library, path: ?[]const u8) void {
        var i = l.away.items.len;
        while (i > 0) {
            i -= 1;
            if (path == null or std.mem.eql(u8, l.away.items[i].path, path.?)) l.gpa.free(l.away.orderedRemove(i).path);
        }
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
        for (l.queue.items) |o| l.gpa.free(o.path);
        l.queue.deinit(l.gpa);
        l.queue = .empty;
        l.forget(null);
        l.away.deinit(l.gpa);
        l.away = .empty;
        for (l.gone.items) |g| l.gpa.free(g.path);
        l.gone.deinit(l.gpa);
        l.gone = .empty;
        while (l.failures.items.len > 0) l.forgive(l.failures.items.len - 1);
        l.failures.deinit(l.gpa);
        l.failures = .empty;
        l.phase = .idle;
    }

    /// For the main thread, after the chart thread ended.
    pub fn deinit(l: *Library) void {
        for ([_]*state.List{ &l.sets_list, &l.paths_list, &l.boxes_list, &l.progress }) |x| x.deinit();
    }

    // ---- Actions --------------------------------------------------------------

    pub fn prepare(l: *Library, path: [:0]const u8) void {
        if (l.sets == null) return l.show(.failed, "the app has no folder for its charts");
        // A set whose work comes to its end can start again after it.
        for (l.queue.items, 0..) |o, i| if (std.mem.eql(u8, o.path, path) and !(i == 0 and l.stopped)) return;
        const own = l.gpa.dupeSentinel(u8, path, 0) catch return;
        l.queue.append(l.gpa, .{ .path = own }) catch return l.gpa.free(own);
        l.forget(path);
        l.save();
    }

    /// The charts that are ready stay.
    pub fn stop(l: *Library) void {
        while (l.queue.items.len > 1) l.gpa.free(l.queue.pop().?.path);
        l.forget(null);
        if (l.queue.items.len == 0) return l.save();
        l.stopped = true;
        l.save();
        if (l.bake) |b| l.api.bake_cancel(b);
    }

    pub fn add(l: *Library, path: [:0]const u8) void {
        if (l.sets) |s| _ = l.api.add(s, path);
        l.publish();
    }

    /// Takes the set from the list, and deletes the charts that the app made
    /// of it. The files of the person stay.
    pub fn remove(l: *Library, path: [:0]const u8) void {
        const s = l.sets orelse return;
        // The core would write into a set that is gone.
        if (l.queue.items.len > 0 and std.mem.eql(u8, l.queue.items[0].path, path)) {
            l.stopped = true;
            if (l.bake) |b| l.api.bake_cancel(b);
        }
        // Else its turn would put it on the list again.
        var i = l.queue.items.len;
        while (i > 1) {
            i -= 1;
            if (std.mem.eql(u8, l.queue.items[i].path, path)) l.gpa.free(l.queue.orderedRemove(i).path);
        }
        l.forget(path);
        l.save();
        if (l.api.remove(s, path) != 0) {
            if (l.gpa.dupeSentinel(u8, path, 0)) |own| {
                l.gone.append(l.gpa, .{ .path = own }) catch l.gpa.free(own);
            } else |_| {}
        }
        l.publish();
    }

    pub fn turn(l: *Library, path: [:0]const u8, on: bool) void {
        if (l.sets) |s| _ = l.api.set_on(s, path, @intFromBool(on));
        l.publish();
    }

    /// The chart draws the cells of an office from their own files, and `prepare`
    /// has nothing to do for them. The core keeps it for the next start.
    pub fn fromFiles(l: *Library, on: bool) void {
        if (l.sets) |s| l.api.set_from_files(s, @intFromBool(on));
        l.publish();
    }

    // ---- The work ---------------------------------------------------------------

    /// One look. Gives the milliseconds to the next one, or null when nothing
    /// is at work.
    pub fn step(l: *Library) ?i64 {
        const s = l.sets orelse return null;
        const changed = l.api.changed(s) != 0;
        if (changed) {
            l.changes +%= 1;
            l.publish();
        }
        l.clean(s);
        if (l.queue.items.len > 0) l.advance(s, l.queue.items[0].path);
        return if (l.queue.items.len > 0 or l.gone.items.len > 0 or l.reads(s)) look_ms else null;
    }

    /// Deletes the prepared charts of the sets that are gone. The folder gets
    /// another name at once, and a thread of its own deletes it.
    fn clean(l: *Library, s: *c.Sets) void {
        const root = l.root orelse return;
        var any = false;
        var i: usize = 0;
        while (i < l.gone.items.len) {
            const g = &l.gone.items[i];
            var name: [512]u8 = undefined;
            const dir = name[0..l.api.prepared_name(g.path, &name, name.len)];
            // The work still writes into it.
            if (l.phase != .idle and l.same(l.queue.items[0].path, dir)) {
                i += 1;
                continue;
            }
            if (!l.inUse(s, dir)) {
                if (l.bin(root, dir)) |moved| any = any or moved else |_| {
                    g.tries += 1;
                    if (g.tries < tries_max) {
                        i += 1;
                        continue;
                    }
                }
            }
            l.gpa.free(g.path);
            _ = l.gone.orderedRemove(i);
        }
        if (any) l.sweep(root);
    }

    /// Two sets with the same name in two places have one folder.
    fn inUse(l: *Library, s: *c.Sets, dir: []const u8) bool {
        var n: usize = 0;
        for (slice(c.Set, l.api.all(s, &n), n)) |x| if (l.same(x.path orelse continue, dir)) return true;
        return false;
    }

    /// Many systems see no difference between "Bay" and "bay".
    fn same(l: *Library, path: [*:0]const u8, dir: []const u8) bool {
        var name: [512]u8 = undefined;
        return std.ascii.eqlIgnoreCase(name[0..l.api.prepared_name(path, &name, name.len)], dir);
    }

    /// False when the set had no prepared chart.
    fn bin(l: *Library, root: []const u8, dir: []const u8) !bool {
        // Never the root itself, and nothing outside of it.
        if (dir.len == 0 or dir[0] == '.' or std.mem.findAny(u8, dir, "/\\") != null) return false;
        const from = try std.fs.path.joinZ(l.gpa, &.{ root, dir });
        defer l.gpa.free(from);
        if (!disk.exists(l.io, from)) return false;
        l.bins += 1;
        var buf: [96]u8 = undefined;
        const name = try std.fmt.bufPrint(&buf, "{s}{x}-{d}", .{ std.mem.span(l.api.trash_prefix()), std.Io.Clock.real.now(l.io).toMilliseconds(), l.bins });
        const to = try std.fs.path.joinZ(l.gpa, &.{ root, name });
        defer l.gpa.free(to);
        try disk.rename(l.io, from, to);
        return true;
    }

    /// Deletes what `bin` moved, also from a run that ended too early. When
    /// the app ends in the middle, the next start does the rest.
    fn sweep(l: *Library, root: []const u8) void {
        const a = std.heap.page_allocator;
        const own = a.dupeSentinel(u8, root, 0) catch return;
        const t = std.Thread.spawn(.{}, sweepThread, .{ l.api, own }) catch return a.free(own);
        t.detach();
    }
    fn sweepThread(api: *const c.LibraryApi, root: [:0]u8) void {
        _ = api.sweep(root);
        std.heap.page_allocator.free(root);
    }

    fn advance(l: *Library, s: *c.Sets, path: [:0]const u8) void {
        switch (l.phase) {
            .idle => {
                l.last = .{};
                l.bands = @splat(0);
                for (l.failures.items, 0..) |f, i| if (std.mem.eql(u8, f.path, path)) {
                    l.forgive(i);
                    break;
                };
                l.fresh = l.api.add(s, path) != 0;
                // The files can be other ones by now. At the start the core
                // reads each set anyway.
                const first = &l.queue.items[0];
                const reading = first.again and if (l.find(s, path)) |set| set.scanned == 0 else false;
                if (!l.fresh and !reading) _ = l.api.rescan(s, path);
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
                    l.finish(s, .failed, if (set.refused > 0 and set.unprepared == 0 and std.ascii.endsWithIgnoreCase(path, ".zip")) "the file is damaged, or a part of it is missing" else if (set.refused > 0) "the chart could not be read" else if (set.unknown > 0) "Lookout cannot read it, and it can be encrypted" else "there is no chart in it");
                l.queue.items[0].begins += 1;
                l.save();
                l.start(path, files) catch |e| return l.finish(s, .failed, switch (e) {
                    error.OutOfMemory => "out of memory",
                    error.Folder => "the app cannot write its charts",
                    error.Start => "the work did not start",
                });
                l.phase = .working;
                l.show(.working, "");
            },
            .working => {
                const b = l.bake.?;
                const before = l.last;
                l.api.bake_poll(b, &l.last);
                if (l.last.baked > before.baked and l.queue.items[0].begins > 0) {
                    l.queue.items[0].begins = 0;
                    if (!l.stopped) l.save();
                }
                if (l.last.running != 0) {
                    if (before.done != l.last.done or before.total != l.last.total or !std.mem.eql(u8, &before.chart, &l.last.chart)) l.show(.working, "");
                    // A scale that is whole goes onto the chart while the next one is made.
                    if (!l.stopped and l.last.done < l.last.total and l.scalesDone(l.last.done) > l.scalesDone(before.done)) _ = l.api.rescan(s, path);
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

    /// How many scales are whole when `done` files are. The wide ones come first.
    fn scalesDone(l: *const Library, done: u32) usize {
        var n: usize = 0;
        var sum: u32 = 0;
        for (l.bands) |b| {
            sum += b;
            if (b > 0 and done >= sum) n += 1;
        }
        return n;
    }

    fn finish(l: *Library, s: *c.Sets, end: State, why: []const u8) void {
        const path = l.queue.items[0].path;
        // A file with no chart does not stay on the list.
        if (end == .failed and l.fresh) if (l.find(s, path)) |set| if (set.charts + set.pictures == 0) {
            _ = l.api.remove(s, path);
        };
        // The list without this one is on the disk before a person sees the end: an app
        // that closes at once then does not do it again. `save` leaves out what stopped.
        l.stopped = true;
        l.save();
        l.publish();
        l.show(end, why);
        if (end == .failed) l.blame(path, why) catch {};
        l.gpa.free(l.queue.orderedRemove(0).path);
        l.phase = .idle;
        l.stopped = false;
    }

    fn blame(l: *Library, path: [:0]const u8, why: []const u8) Allocator.Error!void {
        if (l.failures.items.len == failures_max) l.forgive(0);
        try l.failures.ensureUnusedCapacity(l.gpa, 1);
        const own = try l.gpa.dupeSentinel(u8, path, 0);
        errdefer l.gpa.free(own);
        l.failures.appendAssumeCapacity(.{ .path = own, .reason = try l.gpa.dupe(u8, why) });
    }

    fn forgive(l: *Library, i: usize) void {
        const f = l.failures.orderedRemove(i);
        l.gpa.free(f.path);
        l.gpa.free(f.reason);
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
            if (i.band >= 1 and i.band <= l.bands.len) l.bands[@intCast(i.band - 1)] += 1;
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

    /// Where a chart is known and not ready: the files that a set which is on
    /// still has to prepare. One with an older chart is not here, as that one
    /// draws. A file in a zip says no place before it is out of it.
    pub fn waiting(l: *Library, a: Allocator) Allocator.Error![]const c.Area {
        var out: std.ArrayList(c.Area) = .empty;
        const s = l.sets orelse return out.items;
        var n: usize = 0;
        for (slice(c.Set, l.api.all(s, &n), n)) |x| {
            if (x.on == 0) continue;
            var len: usize = 0;
            for (slice(c.File, l.api.to_prepare(s, x.path orelse continue, &len), len)) |f| {
                if (f.located != 0 and f.stale == 0) try out.append(a, .{ .west = f.west, .south = f.south, .east = f.east, .north = f.north });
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
            .{ "path", .{ .text = try a.dupe(u8, if (l.queue.items.len > 0) l.queue.items[0].path else "") } },
            .{ "done", .{ .int = p.done } },
            .{ "total", .{ .int = p.total } },
            .{ "chart", .{ .text = try a.dupe(u8, std.mem.sliceTo(&p.chart, 0)) } },
            .{ "reason", .{ .text = try a.dupe(u8, l.shown.reason) } },
        });
        if (l.shown.state == .working and p.left_s >= 0) try f.append(a, .{ "left", .{ .int = p.left_s } });
        // The count goes through the bands in their order.
        var before: u32 = 0;
        var ready = l.bands;
        for (&ready) |*n| {
            const all = n.*;
            n.* = @min(p.done -| before, all);
            before += all;
        }
        if (before > 0) try f.append(a, .{ "bands", try l.bandData(a, &ready, &l.bands) });
        // Those that failed before this one
        if (l.failures.items.len > 0) {
            const out = try a.alloc(Data.Field, l.failures.items.len);
            for (l.failures.items, out) |x, *o| o.* = .{ try a.dupe(u8, x.path), .{ .text = try a.dupe(u8, x.reason) } };
            try f.append(a, .{ "failed", .{ .dict = out } });
        }
        l.progress.put(&arena, try a.dupe(Data, &.{.{ .dict = f.items }}));
    }

    /// `{NAME {done N total N} ...}`, with the bands that have a chart
    pub fn bandData(l: *Library, a: Allocator, ready: *const [6]u32, all: *const [6]u32) Allocator.Error!Data {
        var out: std.ArrayList(Data.Field) = .empty;
        for (ready, all, 1..) |have, total, i| if (total > 0) try out.append(a, .{
            try a.dupe(u8, std.mem.span(l.api.band_name(@intCast(i)) orelse "")),
            .{ .dict = try a.dupe(Data.Field, &.{ .{ "done", .{ .int = have } }, .{ "total", .{ .int = total } } }) },
        });
        return .{ .dict = out.items };
    }

    fn publish(l: *Library) void {
        l.moved = true;
        l.publishSets() catch return;
        l.answers.changed(.{ .LookoutLibrary = true });
    }

    /// The list of the sets comes last. It says that a folder is read, and then the app
    /// looks for the charts of it: it must not find the list of before. With thousands of
    /// charts that list takes some milliseconds.
    fn publishSets(l: *Library) Allocator.Error!void {
        const s = l.sets orelse return;
        var sets: std.heap.ArenaAllocator = .init(l.gpa);
        errdefer sets.deinit();
        const list = try l.setData(sets.allocator(), s);
        var arena: std.heap.ArenaAllocator = .init(l.gpa);
        errdefer arena.deinit();
        const a = arena.allocator();
        var n: usize = 0;
        const paths: []const c.Text = if (l.api.compose(s, &n)) |p| p[0..n] else &.{};
        const out = try a.alloc(Data, paths.len);
        for (paths, out) |p, *o| o.* = try text(a, p);
        const boxes: []const [4]f64 = if (l.api.compose_boxes(s, &n)) |p| p[0..n] else &.{};
        var there: std.heap.ArenaAllocator = .init(l.gpa);
        errdefer there.deinit();
        const places = try there.allocator().alloc(Data, if (boxes.len == paths.len) boxes.len else 0);
        for (places, 0..) |*o, i| {
            o.* = .none;
            if (std.math.isNan(boxes[i][0])) continue;
            const four = try there.allocator().alloc(Data, 4);
            for (four, boxes[i]) |*to, x| to.* = .{ .number = x };
            o.* = .{ .list = four };
        }
        l.boxes_list.put(&there, places);
        l.paths_list.put(&arena, out);
        l.sets_list.put(&sets, list);
    }

    fn setData(l: *Library, a: Allocator, s: *c.Sets) Allocator.Error![]const Data {
        var n: usize = 0;
        const all = slice(c.Set, l.api.all(s, &n), n);
        const out = try a.alloc(Data, all.len);
        for (all, out) |x, *o| {
            const bands = try a.alloc(Data.Field, x.band_count.len);
            for (x.band_count, bands, 1..) |have, *b, i| b.* = .{ try a.dupe(u8, std.mem.span(l.api.band_name(@intCast(i)) orelse "")), .{ .int = @intCast(have) } };
            o.* = .{ .dict = try a.dupe(Data.Field, &.{
                .{ "path", try text(a, x.path) },
                .{ "name", try text(a, x.title) },
                .{ "on", .{ .int = @intFromBool(x.on != 0) } },
                .{ "read", .{ .int = @intFromBool(x.scanned != 0) } },
                .{ "charts", .{ .int = @intCast(x.charts) } },
                .{ "pictures", .{ .int = @intCast(x.pictures) } },
                .{ "unprepared", .{ .int = @intCast(x.to_prepare) } },
                .{ "refused", .{ .int = @intCast(x.refused) } },
                .{ "outdated", .{ .int = @intCast(x.outdated) } },
                .{ "unknown", .{ .int = @intCast(x.unknown) } },
                .{ "incomplete", try l.lacking(a, s, x) },
                .{ "made", .{ .text = try l.made(a, x) } },
                .{ "noaa", .{ .int = @intFromBool(x.managed != 0) } },
                .{ "size", .{ .int = @intCast(x.bytes) } },
                .{ "bands", .{ .dict = bands } },
            }) };
        }
        return out;
    }

    /// The folder of what the app made of a set. A chart of a ZIP that draws from its
    /// own file lies there too.
    fn made(l: *Library, a: Allocator, set: *const c.Set) Allocator.Error![]const u8 {
        const path = set.path orelse return "";
        var name: [512]u8 = undefined;
        const n = l.api.prepared_name(path, &name, name.len);
        return if (n == 0) "" else std.fs.path.join(a, &.{ l.root orelse return "", name[0..n] });
    }

    /// The names of the prepared charts of a set that lack an update
    fn lacking(l: *Library, a: Allocator, s: *c.Sets, set: *const c.Set) Allocator.Error!Data {
        var names: std.ArrayList(Data) = .empty;
        var n: usize = 0;
        if (set.incomplete > 0) if (set.path) |path| for (slice(c.File, l.api.files(s, path, &n), n)) |f| {
            if (f.incomplete != 0) try names.append(a, try text(a, f.name));
        };
        return .{ .list = names.items };
    }

    fn text(a: Allocator, t: c.Text) Allocator.Error!Data {
        return .{ .text = try a.dupe(u8, std.mem.span(t orelse return .{ .text = "" })) };
    }
};

fn slice(comptime T: type, p: c.List(T), n: usize) []const *const T {
    return if (p) |x| x[0..n] else &.{};
}
