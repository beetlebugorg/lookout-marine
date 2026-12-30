//! The charts of a folder, as the last look into it found them.
//!
//! To say what a source is, the engine reads the whole file. For all charts of
//! NOAA that is 7,236 files and 11 seconds on a Pi 5 after its start, for files
//! that did not change since yesterday. Of a prepared chart it reads only the start
//! and the metadata, and that is still 6 seconds. So the rows of the last look stay
//! in a text file, with the size and the times of each chart. The next look asks the
//! folder for these, and only a chart that is new or differs is read.
//!
//! The charts of a .zip have one size and one time, those of the archive.
//!
//! The file is in a folder of the cache for each version of the engine
//! (root.zig), because another engine can read a source in another way, and an older
//! one made a prepared chart that is outdated now. Without the file each chart is read
//! again, and nothing else changes.

const std = @import("std");
const library = @import("library.zig");
const bake = @import("shell/bake.zig");

const Row = library.InventoryRow;

/// The first line. A file with another one is not read. Its number goes up when
/// the engine says something else about a chart, as builds between two releases
/// have the same version.
const head = "lookout charts 2";

/// A file that changed less than this before the look can change again and keep
/// its size and its times, as some file systems count in steps of 2 seconds.
const settled_ns: i128 = 3 * std.time.ns_per_s;

/// More new files than one in `few` go to the engine as the whole folder,
/// because that reads on all cores.
const few = 8;

const Known = struct { bytes: u64, mtime: i128, ctime: i128, row: Row };

/// The rows of `root`, as `ask` gives them, with the charts of the last look
/// from the file for `root` in the folder `memory`. The rows have the order of
/// the engine: by path. A `root` that is no folder goes to `ask` as it is.
pub fn take(
    io: std.Io,
    memory: []const u8,
    ask: library.TakeInventory,
    ctx: ?*anyopaque,
    alloc: std.mem.Allocator,
    root: []const u8,
    out: *std.ArrayList(Row),
) bool {
    var arena = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer arena.deinit();
    return remembering(arena.allocator(), io, memory, ask, ctx, alloc, root, out) catch |e| switch (e) {
        // Half of the rows are no list.
        error.OutOfMemory => {
            drop(alloc, out);
            return false;
        },
        else => {
            drop(alloc, out);
            return ask(ctx, alloc, root, out);
        },
    };
}

fn drop(alloc: std.mem.Allocator, out: *std.ArrayList(Row)) void {
    for (out.items) |r| {
        alloc.free(r.path);
        alloc.free(r.name);
    }
    out.clearRetainingCapacity();
}

/// `BASE.000`, or an update of it.
fn isSource(name: []const u8) bool {
    if (name.len < 5 or name[name.len - 4] != '.') return false;
    for (name[name.len - 3 ..]) |c| if (!std.ascii.isDigit(c)) return false;
    return true;
}

/// A source, or a prepared chart
fn isKept(name: []const u8) bool {
    return isSource(name) or std.ascii.endsWithIgnoreCase(name, ".pmtiles");
}

/// A picture of a chart, which the engine looks at each time.
fn isPicture(name: []const u8) bool {
    for ([_][]const u8{ ".mbtiles", ".kap", ".bsb" }) |e| {
        if (std.ascii.endsWithIgnoreCase(name, e)) return true;
    }
    return false;
}

fn remembering(
    a: std.mem.Allocator,
    io: std.Io,
    memory: []const u8,
    ask: library.TakeInventory,
    ctx: ?*anyopaque,
    alloc: std.mem.Allocator,
    root: []const u8,
    out: *std.ArrayList(Row),
) !bool {
    if (bake.isArchive(root)) if (std.Io.Dir.cwd().statFile(io, root, .{})) |st| {
        if (st.kind == .file) return ofArchive(a, io, memory, ask, ctx, alloc, root, st, out);
    } else |_| {};
    const cwd = std.Io.Dir.cwd();
    var dir = try cwd.openDir(io, root, .{ .iterate = true });
    defer dir.close(io);

    var known = std.StringHashMap(Known).init(a);
    const file = try std.fmt.allocPrint(a, "{s}/sources-{x:0>16}.txt", .{ memory, std.hash.Wyhash.hash(0, root) });
    const last = try read(a, io, file, root, &known);

    var kept: usize = 0;
    var keeps = false;
    var paths = std.ArrayList([]const u8).empty;
    var stats = std.StringHashMap(std.Io.File.Stat).init(a);
    var walker = try dir.walk(a);
    defer walker.deinit();
    while (try walker.next(io)) |e| {
        if (e.kind != .file) continue;
        const keep = isKept(e.basename);
        if (!keep and !isPicture(e.basename)) continue;
        const path = try std.fs.path.join(a, &.{ root, e.path });
        if (keep) {
            keeps = true;
            const st = try dir.statFile(io, e.path, .{});
            try stats.put(path, st);
            if (known.get(path)) |k| {
                if (k.bytes == st.size and k.mtime == st.mtime.nanoseconds and k.ctime == st.ctime.nanoseconds) {
                    try append(alloc, out, k.row);
                    kept += 1;
                    continue;
                }
            }
        }
        try paths.append(a, path);
    }

    if (paths.items.len * few > kept + paths.items.len) {
        drop(alloc, out);
        kept = 0;
        if (!ask(ctx, alloc, root, out)) return false;
    } else for (paths.items) |path| {
        if (!ask(ctx, alloc, path, out)) return false;
    }
    sort(out.items);
    // A disk that takes no file only costs the time of the next look.
    if (keeps) write(a, io, file, last, root, out.items, &stats) catch {};
    return true;
}

/// The rows of the .zip `root`, whose charts draw from there.
fn ofArchive(
    a: std.mem.Allocator,
    io: std.Io,
    memory: []const u8,
    ask: library.TakeInventory,
    ctx: ?*anyopaque,
    alloc: std.mem.Allocator,
    root: []const u8,
    st: std.Io.File.Stat,
    out: *std.ArrayList(Row),
) !bool {
    const look: *const library.Look = if (ctx) |p| @ptrCast(@alignCast(p)) else &.{};
    // Only the names are asked for, and they come at once.
    if (!look.into_zip) return ask(ctx, alloc, root, out);
    const whole = try std.fmt.allocPrint(a, "{s}\t{d}", .{ root, st.size });
    const file = try std.fmt.allocPrint(a, "{s}/sources-{x:0>16}.txt", .{ memory, std.hash.Wyhash.hash(0, root) });
    var known = std.StringHashMap(Known).init(a);
    const last = try read(a, io, file, whole, &known);
    var it = known.valueIterator();
    while (it.next()) |k| {
        if (k.mtime != st.mtime.nanoseconds or k.ctime != st.ctime.nanoseconds) break;
        try append(alloc, out, k.row);
    } else if (known.count() > 0) {
        sort(out.items);
        return true;
    }
    drop(alloc, out);
    if (!ask(ctx, alloc, root, out)) return false;
    var stats = std.StringHashMap(std.Io.File.Stat).init(a);
    for (out.items) |r| {
        // A list with a hole would hide this one the next time.
        if (!isWritable(r)) return true;
        var own = st;
        own.size = r.bytes;
        try stats.put(r.path, own);
    }
    write(a, io, file, last, whole, out.items, &stats) catch {};
    return true;
}

fn sort(rows: []Row) void {
    std.mem.sort(Row, rows, {}, struct {
        fn lessThan(_: void, x: Row, y: Row) bool {
            return std.mem.lessThan(u8, x.path, y.path);
        }
    }.lessThan);
}

fn append(alloc: std.mem.Allocator, out: *std.ArrayList(Row), row: Row) !void {
    var own = row;
    own.path = try alloc.dupe(u8, row.path);
    errdefer alloc.free(own.path);
    own.name = try alloc.dupe(u8, row.name);
    errdefer alloc.free(own.name);
    try out.append(alloc, own);
}

/// The lines after the head and the folder: the size, the two times, the kind,
/// the scale, the edition, the update, `outdated` and `incomplete` as 0 or 1, the four
/// bounds or `-`, the name, and the path. A tab is between two of them. Gives the text
/// of the file.
fn read(a: std.mem.Allocator, io: std.Io, file: []const u8, root: []const u8, known: *std.StringHashMap(Known)) ![]const u8 {
    const text = std.Io.Dir.cwd().readFileAlloc(io, file, a, .limited(64 << 20)) catch return "";
    // The last line says that the file is whole.
    if (!std.mem.endsWith(u8, text, "\nend\n")) return text;
    var lines = std.mem.splitScalar(u8, text[0 .. text.len - "\nend\n".len], '\n');
    if (!std.mem.eql(u8, lines.next() orelse "", head)) return text;
    if (!std.mem.eql(u8, lines.next() orelse "", root)) return text;
    while (lines.next()) |line| {
        const k = parse(line) orelse {
            known.clearRetainingCapacity();
            return text;
        };
        try known.put(k.row.path, k);
    }
    return text;
}

fn parse(line: []const u8) ?Known {
    var f = std.mem.splitScalar(u8, line, '\t');
    var k: Known = undefined;
    k.bytes = std.fmt.parseInt(u64, f.next() orelse return null, 10) catch return null;
    k.mtime = std.fmt.parseInt(i128, f.next() orelse return null, 10) catch return null;
    k.ctime = std.fmt.parseInt(i128, f.next() orelse return null, 10) catch return null;
    k.row = .{ .path = "", .bytes = k.bytes };
    k.row.kind = std.meta.stringToEnum(library.InventoryKind, f.next() orelse return null) orelse return null;
    k.row.scale = std.fmt.parseInt(i32, f.next() orelse return null, 10) catch return null;
    k.row.edition = std.fmt.parseInt(u32, f.next() orelse return null, 10) catch return null;
    k.row.update = std.fmt.parseInt(u32, f.next() orelse return null, 10) catch return null;
    k.row.outdated = flag(f.next()) orelse return null;
    k.row.incomplete = flag(f.next()) orelse return null;
    const bounds = f.next() orelse return null;
    if (!std.mem.eql(u8, bounds, "-")) {
        var b: [4]f64 = undefined;
        var parts = std.mem.splitScalar(u8, bounds, ' ');
        for (&b) |*v| v.* = std.fmt.parseFloat(f64, parts.next() orelse return null) catch return null;
        k.row.bounds = b;
    }
    k.row.name = f.next() orelse return null;
    k.row.path = f.next() orelse return null;
    return if (f.next() == null and k.row.path.len > 0) k else null;
}

fn flag(text: ?[]const u8) ?bool {
    const s = text orelse return null;
    if (std.mem.eql(u8, s, "1")) return true;
    return if (std.mem.eql(u8, s, "0")) false else null;
}

/// A file that is no chart may be one that could not be read this time.
fn isWritable(r: Row) bool {
    return r.kind != .other and std.mem.indexOfAny(u8, r.path, "\t\n") == null and std.mem.indexOfAny(u8, r.name, "\t\n") == null;
}

/// Writes the list, when it differs from the text `last` of its file.
fn write(
    a: std.mem.Allocator,
    io: std.Io,
    file: []const u8,
    last: []const u8,
    root: []const u8,
    rows: []const Row,
    stats: *const std.StringHashMap(std.Io.File.Stat),
) !void {
    const now = std.Io.Clock.real.now(io).nanoseconds;
    var text = std.Io.Writer.Allocating.init(a);
    const w = &text.writer;
    try w.print("{s}\n{s}\n", .{ head, root });
    for (rows) |r| {
        const st = stats.get(r.path) orelse continue;
        if (!isWritable(r) or r.bytes != st.size) continue;
        if (now - @max(st.mtime.nanoseconds, st.ctime.nanoseconds) < settled_ns) continue;
        try w.print("{d}\t{d}\t{d}\t{t}\t{d}\t{d}\t{d}\t{d}\t{d}\t", .{ st.size, st.mtime.nanoseconds, st.ctime.nanoseconds, r.kind, r.scale, r.edition, r.update, @intFromBool(r.outdated), @intFromBool(r.incomplete) });
        if (r.bounds) |b| try w.print("{d} {d} {d} {d}", .{ b[0], b[1], b[2], b[3] }) else try w.writeByte('-');
        try w.print("\t{s}\t{s}\n", .{ r.name, r.path });
    }
    try w.writeAll("end\n");
    if (std.mem.eql(u8, last, text.written())) return;
    var atomic = try std.Io.Dir.cwd().createFileAtomic(io, file, .{ .replace = true });
    defer atomic.deinit(io);
    try atomic.file.writeStreamingAll(io, text.written());
    try atomic.replace(io);
}

// ---- tests --------------------------------------------------------------------

const t = std.testing;

/// Names each file under a path, and counts the files that it had to read. The
/// first letter of a file is its edition.
const Engine = struct {
    read: usize = 0,
    /// The files cannot be read, so each one is no chart.
    loose: bool = false,

    fn ask(ctx: ?*anyopaque, alloc: std.mem.Allocator, path: []const u8, out: *std.ArrayList(Row)) bool {
        const self: *Engine = @ptrCast(@alignCast(ctx.?));
        const io = std.Io.Threaded.global_single_threaded.io();
        var dir = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch {
            self.one(alloc, io, path, out) catch return false;
            return true;
        };
        defer dir.close(io);
        var w = dir.walk(alloc) catch return false;
        defer w.deinit();
        while (w.next(io) catch return false) |e| {
            if (e.kind != .file) continue;
            const p = std.fs.path.join(alloc, &.{ path, e.path }) catch return false;
            defer alloc.free(p);
            self.one(alloc, io, p, out) catch return false;
        }
        return true;
    }

    fn one(self: *Engine, alloc: std.mem.Allocator, io: std.Io, path: []const u8, out: *std.ArrayList(Row)) !void {
        self.read += 1;
        const data = try std.Io.Dir.cwd().readFileAlloc(io, path, alloc, .limited(1000));
        defer alloc.free(data);
        const base = std.fs.path.basename(path);
        const source = isSource(base);
        try append(alloc, out, .{
            .path = path,
            .name = if (source) base[0 .. base.len - 4] else base,
            .kind = if (self.loose) .other else if (!source) .baked else if (std.mem.endsWith(u8, base, ".000")) .source else .update,
            .bytes = data.len,
            .scale = 12000,
            .bounds = if (source) .{ -76.5, 38.9, -76.25, 39.0125 } else null,
            .edition = data[0] - '0',
            .update = 3,
            // A file made by an older engine has the edition 0, and a half one 1.
            .outdated = !source and data[0] == '0',
            .incomplete = !source and data[0] == '1',
        });
    }
};

const Look = struct {
    tmp: std.testing.TmpDir,
    root: []u8,
    memory: []u8,
    engine: Engine = .{},

    const io = std.Io.Threaded.global_single_threaded.io();

    fn init() !Look {
        var tmp = t.tmpDir(.{ .iterate = true });
        try tmp.dir.createDirPath(io, "charts/a");
        try tmp.dir.createDirPath(io, "memory");
        return .{
            .tmp = tmp,
            .root = try std.fmt.allocPrint(t.allocator, ".zig-cache/tmp/{s}/charts", .{tmp.sub_path}),
            .memory = try std.fmt.allocPrint(t.allocator, ".zig-cache/tmp/{s}/memory", .{tmp.sub_path}),
        };
    }

    fn deinit(self: *Look) void {
        t.allocator.free(self.root);
        t.allocator.free(self.memory);
        self.tmp.cleanup();
    }

    fn put(self: *Look, name: []const u8, data: []const u8) !void {
        try self.tmp.dir.writeFile(io, .{ .sub_path = name, .data = data });
    }

    /// The rows as text with "/" in each path, and the number of files that the
    /// engine read.
    fn look(self: *Look, buf: []u8) ![]const u8 {
        self.engine.read = 0;
        var rows = std.ArrayList(Row).empty;
        defer {
            drop(t.allocator, &rows);
            rows.deinit(t.allocator);
        }
        try t.expect(take(io, self.memory, Engine.ask, &self.engine, t.allocator, self.root, &rows));
        var w = std.Io.Writer.fixed(buf);
        for (rows.items) |r| {
            try w.print("{s} {s} {t} {d} {d}.{d} {any} {} {}\n", .{ r.path[self.root.len + 1 ..], r.name, r.kind, r.bytes, r.edition, r.update, r.bounds, r.outdated, r.incomplete });
        }
        std.mem.replaceScalar(u8, w.buffered(), '\\', '/');
        return w.buffered();
    }

    /// Makes the last look old enough: the file has the times of now.
    fn settle(self: *Look) void {
        _ = self;
        io.sleep(.fromMilliseconds(settled_ns / std.time.ns_per_ms + 50), .awake) catch {};
    }
};

test "a second look reads only what is new or differs, and says the same" {
    var l = try Look.init();
    defer l.deinit();
    for (0..40) |i| {
        var name: [40]u8 = undefined;
        try l.put(try std.fmt.bufPrint(&name, "charts/a/US5MD{d:0>2}M.000", .{i}), "4 one");
    }
    try l.put("charts/a/US5MD03M.001", "4 update");
    try l.put("charts/a/US5MD03M.pmtiles", "0 prepared");
    try l.put("charts/a/US5MD04M.pmtiles", "1 prepared");
    try l.put("charts/a/US5MD05M.pmtiles", "2 prepared");
    try l.put("charts/a/13283.kap", "7 picture");
    var one: [8000]u8 = undefined;
    var two: [8000]u8 = undefined;

    // A file that is this new does not stay in the list.
    _ = try l.look(&one);
    try t.expectEqual(@as(usize, 45), l.engine.read);
    _ = try l.look(&one);
    try t.expectEqual(@as(usize, 45), l.engine.read);
    l.settle();
    const first = try l.look(&one);
    try t.expectEqual(@as(usize, 45), l.engine.read);

    // Only the picture.
    try t.expectEqualStrings(first, try l.look(&two));
    try t.expectEqual(@as(usize, 1), l.engine.read);
    for ([_][]const u8{ "US5MD03M.pmtiles baked 10 0.3 null true false", "US5MD04M.pmtiles baked 10 1.3 null false true", "US5MD05M.pmtiles baked 10 2.3 null false false" }) |row| {
        try t.expect(std.mem.indexOf(u8, first, row) != null);
    }

    // Two differ with the same size, one is new, and one went.
    try l.put("charts/a/US5MD03M.pmtiles", "2 made now");
    try l.put("charts/a/US5MD04M.000", "5 two");
    try l.put("charts/a/US5MD90M.000", "1 new");
    try l.tmp.dir.deleteFile(Look.io, "charts/a/US5MD05M.000");
    const next = try l.look(&two);
    try t.expectEqual(@as(usize, 4), l.engine.read);
    try t.expect(std.mem.indexOf(u8, next, "US5MD03M.pmtiles baked 10 2.3 null false false") != null);
    try t.expect(std.mem.indexOf(u8, next, "a/US5MD04M.000 US5MD04M source 5 5.3") != null);
    try t.expect(std.mem.indexOf(u8, next, "a/US5MD90M.000 US5MD90M source 5 1.3") != null);
    try t.expect(std.mem.indexOf(u8, next, "US5MD05M.000") == null);
    try t.expectEqual(@as(usize, 45), std.mem.count(u8, next, "\n"));
}

test "a broken list, or one of another form, is no list" {
    var l = try Look.init();
    defer l.deinit();
    try l.put("charts/US5MD01M.000", "4 one");
    try l.put("charts/US5MD02M.000", "4 one");
    l.settle();
    var one: [2000]u8 = undefined;
    var two: [2000]u8 = undefined;
    const first = try l.look(&one);
    try t.expectEqualStrings(first, try l.look(&two));
    try t.expectEqual(@as(usize, 0), l.engine.read);

    const name = try std.fmt.allocPrint(t.allocator, "memory/sources-{x:0>16}.txt", .{std.hash.Wyhash.hash(0, l.root)});
    defer t.allocator.free(name);
    const good = try l.tmp.dir.readFileAlloc(Look.io, name, t.allocator, .limited(4000));
    defer t.allocator.free(good);
    const older = try std.mem.replaceOwned(u8, t.allocator, good, head, "lookout sources 1");
    defer t.allocator.free(older);
    const bad = try std.mem.replaceOwned(u8, t.allocator, good, "\tsource\t", "\tsauce\t");
    defer t.allocator.free(bad);
    for ([_][]const u8{ "", good[0 .. good.len - 9], older, bad }) |text| {
        try l.put(name, text);
        try t.expectEqualStrings(first, try l.look(&two));
        try t.expectEqual(@as(usize, 2), l.engine.read);
    }
    // No folder for the list: each look reads all.
    try l.tmp.dir.deleteTree(Look.io, "memory");
    try t.expectEqualStrings(first, try l.look(&two));
    try t.expectEqual(@as(usize, 2), l.engine.read);
}

test "a chart that could not be read one time is read again" {
    var l = try Look.init();
    defer l.deinit();
    try l.put("charts/US5MD01M.000", "4 one");
    l.settle();
    var buf: [2000]u8 = undefined;
    l.engine.loose = true;
    try t.expect(std.mem.indexOf(u8, try l.look(&buf), " other ") != null);
    l.engine.loose = false;
    try t.expect(std.mem.indexOf(u8, try l.look(&buf), " source ") != null);
}

test "a list that says the same is not written again" {
    var l = try Look.init();
    defer l.deinit();
    try l.put("charts/US5MD01M.000", "4 one");
    try l.put("charts/US5MD02M.000", "4 one");
    l.settle();
    var buf: [2000]u8 = undefined;
    // With `loose` neither one is kept, as with the catalog of an exchange set.
    for ([_]bool{ true, false }) |loose| {
        l.engine.loose = loose;
        _ = try l.look(&buf);
        const name = try std.fmt.allocPrint(t.allocator, "memory/sources-{x:0>16}.txt", .{std.hash.Wyhash.hash(0, l.root)});
        defer t.allocator.free(name);
        const before = try l.tmp.dir.statFile(Look.io, name, .{});
        _ = try l.look(&buf);
        const after = try l.tmp.dir.statFile(Look.io, name, .{});
        try t.expectEqual(before.inode, after.inode);
        try t.expectEqual(before.mtime.nanoseconds, after.mtime.nanoseconds);
    }
}

test "the charts of a zip are read one time, until the zip differs" {
    var l = try Look.init();
    defer l.deinit();
    const Zip = struct {
        var read_it: usize = 0;

        fn ask(_: ?*anyopaque, alloc: std.mem.Allocator, _: []const u8, out: *std.ArrayList(Row)) bool {
            read_it += 1;
            for ([_][]const u8{ "ENC_ROOT/US5MD1MC.000", "ENC_ROOT/US5MD1MC.001" }, [_]library.InventoryKind{ .source, .update }) |path, kind|
                append(alloc, out, .{ .path = path, .name = "US5MD1MC", .kind = kind, .bytes = 70, .scale = 12000, .edition = 4 }) catch return false;
            return true;
        }
        fn look(self: *Look, into: bool) !usize {
            read_it = 0;
            const root = try std.fmt.allocPrint(t.allocator, "{s}/set.zip", .{self.root});
            defer t.allocator.free(root);
            var rows = std.ArrayList(Row).empty;
            defer {
                drop(t.allocator, &rows);
                rows.deinit(t.allocator);
            }
            var how: library.Look = .{ .into_zip = into };
            try t.expect(take(Look.io, self.memory, ask, &how, t.allocator, root, &rows));
            try t.expectEqual(@as(usize, 2), rows.items.len);
            try t.expectEqualStrings("ENC_ROOT/US5MD1MC.000", rows.items[0].path);
            try t.expectEqual(@as(u32, 4), rows.items[0].edition);
            try t.expectEqual(@as(u64, 70), rows.items[0].bytes);
            return read_it;
        }
    };
    try l.put("charts/set.zip", "one");
    l.settle();
    try t.expectEqual(@as(usize, 1), try Zip.look(&l, true));
    try t.expectEqual(@as(usize, 0), try Zip.look(&l, true));
    // With the names alone nothing is remembered.
    try t.expectEqual(@as(usize, 1), try Zip.look(&l, false));
    try l.put("charts/set.zip", "two, and longer");
    try t.expectEqual(@as(usize, 1), try Zip.look(&l, true));
}
