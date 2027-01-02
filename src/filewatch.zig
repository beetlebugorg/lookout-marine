//! Charts that draw from the files of a person, who can replace such a file while its
//! chart is open. A tile that is ready does not read the file again, so without this the
//! old chart stays on the screen.
//!
//! A thread looks at the files, as a drive can take long to answer. A file that changed
//! counts when it was the same in two looks: a copy is not finished before that.

const std = @import("std");

/// The time from one look to the next
pub const every_ms = 5_000;
/// More charts than this come with the next look, so that few are in the memory twice.
const most = 16;
/// An update has its name in the folder before all of it is there, and the time of the folder
/// stays from then on. So after a change this many looks read the updates themselves, and
/// after that one look of this many does, as a copy can rest for longer.
const wary = 12;

/// A file as it was. `beside` stands for the updates of a chart in the same folder.
pub const State = struct {
    size: u64,
    changed: i96,
    inode: std.Io.File.INode,
    folder: i96 = 0,
    beside: u64 = 0,

    fn same(a: State, b: State) bool {
        return a.size == b.size and a.changed == b.changed and a.inode == b.inode and a.beside == b.beside;
    }
};

/// Where a chart is: the file itself, or the ZIP that holds it
pub const Place = struct { file: []const u8, zip: bool = false };

/// `open` gives a chart from its path, and `close` takes back one that nobody wants.
pub fn Watch(comptime Opened: type, comptime placeOf: fn ([]const u8) Place, comptime open: fn ([:0]const u8) Opened, comptime close: fn (Opened) void) type {
    return struct {
        const Self = @This();
        const Seen = struct {
            open: State,
            last: State,
            look: u32,
            calm: u8 = wary,

            /// True when the time of the folder is enough at `turn`. The charts have their
            /// turns one after the other, so that no look reads all of a large folder.
            fn isCalm(o: *const @This(), turn: usize) bool {
                return o.calm >= wary and (o.last.beside == 0 or turn % wary != 0);
            }
        };
        pub const Change = struct { path: [:0]const u8, now: Opened };

        gpa: std.mem.Allocator,
        /// Of the thread while one runs
        seen: std.StringHashMapUnmanaged(Seen) = .empty,
        look: u32 = 0,
        names: std.heap.ArenaAllocator,
        paths: []const [:0]const u8 = &.{},
        changes: std.ArrayList(Change) = .empty,
        thread: ?std.Thread = null,
        done: std.atomic.Value(bool) = .init(false),
        next_ms: ?i64 = null,

        pub fn init(gpa: std.mem.Allocator) Self {
            return .{ .gpa = gpa, .names = .init(gpa) };
        }

        pub fn deinit(w: *Self) void {
            if (w.thread) |th| th.join();
            for (w.changes.items) |c| close(c.now);
            w.changes.deinit(w.gpa);
            var it = w.seen.keyIterator();
            while (it.next()) |k| w.gpa.free(k.*);
            w.seen.deinit(w.gpa);
            w.names.deinit();
        }

        /// How long until `due` or `changed` has something to do
        pub fn dueIn(w: *const Self, now: i64) ?i64 {
            if (w.thread != null) return if (w.done.load(.acquire)) 0 else 100;
            return @max(0, (w.next_ms orelse return null) - now);
        }

        pub fn due(w: *const Self, now: i64) bool {
            if (w.thread != null) return false;
            return if (w.next_ms) |ms| now >= ms else true;
        }

        /// Looks at the files of `paths`. It copies the names.
        pub fn start(w: *Self, now: i64, paths: []const [:0]const u8) void {
            std.debug.assert(w.thread == null and w.changes.items.len == 0);
            w.next_ms = now + every_ms;
            _ = w.names.reset(.retain_capacity);
            const own = w.names.allocator().alloc([:0]const u8, paths.len) catch return;
            for (paths, own) |p, *o| o.* = w.names.allocator().dupeSentinel(u8, p, 0) catch return;
            w.paths = own;
            w.done.store(false, .monotonic);
            w.thread = std.Thread.spawn(.{}, run, .{w}) catch null;
        }

        /// There is no file to look at. `due` is true at once when there is one again.
        pub fn rest(w: *Self) void {
            std.debug.assert(w.thread == null);
            w.next_ms = null;
            w.look +%= 1;
            w.forget();
        }

        /// The charts whose files changed, opened again, or null while the thread runs. The
        /// caller closes them or keeps them, and then calls `took`.
        pub fn changed(w: *Self) ?[]const Change {
            const th = w.thread orelse return null;
            if (!w.done.load(.acquire)) return null;
            th.join();
            w.thread = null;
            return w.changes.items;
        }

        /// Somebody else opened the chart at `path` again, from the file as it was in `s`.
        /// Not while the thread runs.
        pub fn opened(w: *Self, path: []const u8, s: State) void {
            std.debug.assert(w.thread == null);
            const o = w.seen.getPtr(path) orelse return;
            o.open = s;
            o.last = s;
            o.calm = 0;
        }

        pub fn took(w: *Self) void {
            w.changes.clearRetainingCapacity();
        }

        fn run(w: *Self) void {
            defer w.done.store(true, .release);
            w.look +%= 1;
            var archive: []const u8 = "";
            var state: ?State = null;
            for (w.paths, 0..) |path, i| {
                const at = placeOf(path);
                const old = w.seen.getPtr(path);
                if (!at.zip or !std.mem.eql(u8, archive, at.file)) state = stateOf(at, if (old) |o| if (o.isCalm(w.look +% i)) o.last else null else null);
                archive = if (at.zip) at.file else "";
                const o = old orelse {
                    const s = state orelse continue;
                    w.seen.ensureUnusedCapacity(w.gpa, 1) catch return;
                    const key = w.gpa.dupe(u8, path) catch return;
                    w.seen.putAssumeCapacity(key, .{ .open = s, .last = s, .look = w.look });
                    continue;
                };
                o.look = w.look;
                // A file that is away for now can come back as it was.
                const s = state orelse continue;
                defer o.last = s;
                o.calm = if (s.same(o.last) and s.folder == o.last.folder) @min(o.calm + 1, wary) else 0;
                if (s.same(o.open) or !s.same(o.last) or w.changes.items.len == most) continue;
                w.changes.ensureUnusedCapacity(w.gpa, 1) catch return;
                o.open = s;
                w.changes.appendAssumeCapacity(.{ .path = path, .now = open(path) });
            }
            w.forget();
        }

        /// A chart that is not open any more starts anew when it opens again.
        fn forget(w: *Self) void {
            while (true) {
                var it = w.seen.iterator();
                const key = while (it.next()) |e| {
                    if (e.value_ptr.look != w.look) break e.key_ptr.*;
                } else return;
                _ = w.seen.remove(key);
                w.gpa.free(key);
            }
        }
    };
}

pub fn stateOf(at: Place, last: ?State) ?State {
    const io = std.Io.Threaded.global_single_threaded.io();
    const st = std.Io.Dir.cwd().statFile(io, at.file, .{}) catch return null;
    var s: State = .{ .size = st.size, .changed = st.mtime.nanoseconds, .inode = st.inode };
    if (at.zip) return s;
    const folder = std.fs.path.dirname(at.file) orelse ".";
    s.folder = (std.Io.Dir.cwd().statFile(io, folder, .{}) catch return null).mtime.nanoseconds;
    // A folder with the time of before has the updates of before.
    s.beside = if (last != null and last.?.folder == s.folder) last.?.beside else updatesOf(io, folder, std.fs.path.stem(at.file)) orelse return null;
    return s;
}

/// Stands for the names, sizes, and times of the updates of the chart `name`.
fn updatesOf(io: std.Io, folder: []const u8, name: []const u8) ?u64 {
    var dir = std.Io.Dir.cwd().openDir(io, folder, .{ .iterate = true }) catch return null;
    defer dir.close(io);
    var sum: u64 = 0;
    var it = dir.iterate();
    while (it.next(io) catch return null) |e| {
        if (!std.ascii.eqlIgnoreCase(std.fs.path.stem(e.name), name)) continue;
        const end = std.fs.path.extension(e.name);
        if (end.len != 4) continue;
        // 000 is the chart itself, whose time is known.
        if ((std.fmt.parseInt(u16, end[1..], 10) catch continue) == 0) continue;
        const st = dir.statFile(io, e.name, .{}) catch return null;
        var h: std.hash.Wyhash = .init(0);
        h.update(end);
        h.update(std.mem.asBytes(&[2]i128{ st.size, st.mtime.nanoseconds }));
        // The order of the names in a folder has no meaning.
        sum +%= h.final();
    }
    return sum;
}

const t = std.testing;

const Try = struct {
    var opened: usize = 0;
    var closed: usize = 0;

    fn place(path: []const u8) Place {
        const zip = std.mem.indexOf(u8, path, ".zip/") orelse return .{ .file = path };
        return .{ .file = path[0 .. zip + 4], .zip = true };
    }
    fn open(_: [:0]const u8) usize {
        opened += 1;
        return opened;
    }
    fn close(_: usize) void {
        closed += 1;
    }
    const W = Watch(usize, place, open, close);

    /// The end of the names that changed, in one look.
    fn look(w: *W, buf: []u8, paths: []const [:0]const u8) ![]const u8 {
        w.start(0, paths);
        while (w.dueIn(0) != 0) try std.Thread.yield();
        var out = std.Io.Writer.fixed(buf);
        for (w.changed().?) |c| try out.print("{s} ", .{std.fs.path.basename(c.path)});
        w.took();
        return out.buffered();
    }
};

test "a chart opens again when its file or an update changed and then stayed for one look" {
    const io = std.Io.Threaded.global_single_threaded.io();
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const root = try std.fmt.allocPrint(arena.allocator(), ".zig-cache/tmp/{s}", .{tmp.sub_path});
    var paths: [4][:0]const u8 = undefined;
    for ([_][]const u8{ "A.000", "B.000", "set.zip/C.000", "set.zip/D.000" }, &paths) |n, *p| p.* = try std.fmt.allocPrintSentinel(arena.allocator(), "{s}/{s}", .{ root, n }, 0);
    for ([_][]const u8{ "A.000", "B.000", "set.zip" }) |n| try tmp.dir.writeFile(io, .{ .sub_path = n, .data = "one" });
    var w: Try.W = .init(t.allocator);
    defer w.deinit();
    var buf: [200]u8 = undefined;
    try t.expect(w.due(0));
    try t.expectEqualStrings("", try Try.look(&w, &buf, &paths));
    try t.expect(!w.due(every_ms - 1) and w.due(every_ms));
    try t.expectEqualStrings("", try Try.look(&w, &buf, &paths));

    // A copy that still grows does not open.
    try tmp.dir.writeFile(io, .{ .sub_path = "A.000", .data = "longer" });
    try t.expectEqualStrings("", try Try.look(&w, &buf, &paths));
    try tmp.dir.writeFile(io, .{ .sub_path = "A.000", .data = "longer still" });
    try t.expectEqualStrings("", try Try.look(&w, &buf, &paths));
    try t.expectEqualStrings("A.000 ", try Try.look(&w, &buf, &paths));
    try t.expectEqualStrings("", try Try.look(&w, &buf, &paths));

    // An update is for its own chart, and another file is for none.
    try tmp.dir.writeFile(io, .{ .sub_path = "B.001", .data = "an update" });
    try tmp.dir.writeFile(io, .{ .sub_path = "B.TXT", .data = "a text" });
    try t.expectEqualStrings("", try Try.look(&w, &buf, &paths));
    try t.expectEqualStrings("B.000 ", try Try.look(&w, &buf, &paths));

    // A new ZIP opens each chart of it again.
    try tmp.dir.writeFile(io, .{ .sub_path = "set.zip", .data = "a new edition" });
    try t.expectEqualStrings("", try Try.look(&w, &buf, &paths));
    try t.expectEqualStrings("C.000 D.000 ", try Try.look(&w, &buf, &paths));

    // The name of an update is there before its end is, and it can rest on its way.
    const update = try tmp.dir.createFile(io, "A.001", .{});
    defer update.close(io);
    for ([_][]const u8{ "", "", "A.000 ", "" }, [_][]const u8{ "head", " and", "", " the end" }) |want, part| {
        try update.writeStreamingAll(io, part);
        try t.expectEqualStrings(want, try Try.look(&w, &buf, &paths));
    }
    try t.expectEqualStrings("A.000 ", try Try.look(&w, &buf, &paths));

    // It can rest for longer than that, and also be on its way when the chart opens.
    for (0..2) |_| {
        for (0..wary + 3) |_| try t.expectEqualStrings("", try Try.look(&w, &buf, &paths));
        try update.writeStreamingAll(io, " after a rest");
        var opens: usize = 0;
        for (0..wary + 1) |_| opens += (try Try.look(&w, &buf, &paths)).len;
        try t.expectEqual("A.000 ".len, opens);
        w.rest();
        try t.expectEqualStrings("", try Try.look(&w, &buf, &paths));
    }

    // A file that is away changes nothing, and one that closed is forgotten.
    try tmp.dir.deleteFile(io, "A.000");
    for (0..3) |_| try t.expectEqualStrings("", try Try.look(&w, &buf, &paths));
    try t.expectEqualStrings("", try Try.look(&w, &buf, paths[1..2]));
    try t.expectEqual(1, w.seen.count());

    // With nothing to look at, nobody has to wake.
    w.rest();
    try t.expectEqual(null, w.dueIn(every_ms));
    try t.expect(w.due(0) and w.seen.count() == 0);
}

test "a change that nobody took is closed at the end" {
    const io = std.Io.Threaded.global_single_threaded.io();
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [200]u8 = undefined;
    const path = try std.fmt.bufPrintSentinel(&buf, ".zig-cache/tmp/{s}/A.000", .{tmp.sub_path}, 0);
    try tmp.dir.writeFile(io, .{ .sub_path = "A.000", .data = "one" });
    var w: Try.W = .init(t.allocator);
    var out: [200]u8 = undefined;
    _ = try Try.look(&w, &out, &.{path});
    try tmp.dir.writeFile(io, .{ .sub_path = "A.000", .data = "another" });
    _ = try Try.look(&w, &out, &.{path});
    const before = Try.closed;
    w.start(0, &.{path});
    w.deinit();
    try t.expectEqual(before + 1, Try.closed);
}
