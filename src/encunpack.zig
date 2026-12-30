//! Unpacking an ENC exchange set zip into a directory, so the directory is
//! an ordinary ENC_ROOT. It has no service and opens no socket. The NOAA
//! download calls it once a transfer is on disk.

const std = @import("std");
const noaa = @import("noaa.zig");
const clock = @import("clock.zig");

/// How well the chart at a `.000` reads, with the updates beside it. The engine that
/// draws the chart answers.
pub const Reads = enum { not, part, whole };
pub const Reader = *const fn (path: [*:0]const u8) Reads;

/// What a signed list says of the one chart in an archive.
pub const Want = struct {
    /// The names of S-57 have 8 letters.
    room: [8]u8,
    edition: Edition,
    /// The hash of its archive on the signed list, and the key that signed the list.
    hash: [32]u8 = @splat(0),
    root: [32]u8 = @splat(0),

    pub fn name(w: *const Want) []const u8 {
        return &w.room;
    }
};
pub const Edition = struct { edition: u32, update: u32 };
/// The edition of the chart at a `.000` with the last update beside it, or null when the
/// files are of another chart or of two editions. The engine that draws answers.
pub const Editions = *const fn (path: [*:0]const u8) ?Edition;

/// Where a chart came from: a small file beside it. It moves into place together with the
/// chart, so a chart that came another way has none, and an old one goes with its chart.
pub const Origin = struct {
    /// The archive that the signed list named
    hash: [32]u8,
    root: [32]u8,
    edition: Edition,
    /// When this device compared the archive with the list, in seconds since 1970
    at: i64,

    const file = "checked.txt";
    const most = 256;

    fn write(alloc: std.mem.Allocator, stage: std.Io.Dir, cell: []const u8, w: *const Want, now_ms: i64) !void {
        const path = try std.fmt.allocPrint(alloc, "{s}/" ++ file, .{cell});
        defer alloc.free(path);
        var buf: [most]u8 = undefined;
        const text = try std.fmt.bufPrint(&buf, "1 {x} {x} {d} {d} {d}\n", .{ &w.hash, &w.root, w.edition.edition, w.edition.update, @divFloor(now_ms, 1000) });
        try stage.writeFile(std.Io.Threaded.global_single_threaded.io(), .{ .sub_path = path, .data = text });
    }

    /// The one in the directory of a chart, or null with none or a broken one.
    pub fn read(dir: []const u8) ?Origin {
        const io = std.Io.Threaded.global_single_threaded.io();
        var d = std.Io.Dir.cwd().openDir(io, dir, .{}) catch return null;
        defer d.close(io);
        var buf: [most]u8 = undefined;
        const text = d.readFile(io, file, &buf) catch return null;
        if (text.len == most or !std.mem.endsWith(u8, text, "\n")) return null;
        var it = std.mem.splitScalar(u8, text[0 .. text.len - 1], ' ');
        if (!std.mem.eql(u8, it.first(), "1")) return null;
        var o: Origin = undefined;
        for ([_]*[32]u8{ &o.hash, &o.root }) |h| {
            const hex = it.next() orelse return null;
            if (hex.len != 64) return null;
            _ = std.fmt.hexToBytes(h, hex) catch return null;
        }
        o.edition.edition = std.fmt.parseInt(u32, it.next() orelse return null, 10) catch return null;
        o.edition.update = std.fmt.parseInt(u32, it.next() orelse return null, 10) catch return null;
        o.at = std.fmt.parseInt(i64, it.next() orelse return null, 10) catch return null;
        return if (it.next() == null) o else null;
    }
};

/// A file of 16 MB can hold thousands of times that. A chart of NOAA has some megabytes.
const most_unpacked = 512 << 20;
const most_entries = 2000;

/// The cells of one archive that did not replace those on the disk
pub const Stayed = struct {
    n: u32 = 0,
    /// The first one of them
    room: [16]u8 = undefined,
    len: u8 = 0,

    pub fn name(s: *const Stayed) []const u8 {
        return s.room[0..s.len];
    }
};

/// Unpack the exchange set in the zip at `zip_path` into `dest`.
///
/// Leaving NOAA's zips in place gave the shell a directory of 829 archives,
/// and it bakes a folder of cells or a single archive, so it refused the
/// pick. Extracting turns the directory into an ordinary ENC_ROOT, and a
/// district bundle unpacks the same way a cell does.
///
/// The archive is written beside `dest` first (stageDir), and each cell
/// directory is then renamed into place whole. A process that ends in the
/// middle leaves a cell as it was or complete: half a base cell, or a base
/// with some of its updates missing, would be read as a chart. The edition
/// on the disk goes with the rename, so a reissue's update files never land
/// beside a base they do not apply to.
///
/// An entry in the directory of a cell named in `skip` is left out.
///
/// A cell that came without an update that is on the disk leaves the disk as it
/// is, and so does one that reads worse than the one on the disk.
///
/// With `want` the archive must hold that chart alone, whole and in that edition. Else
/// nothing in `dest` changes, and the error is WrongChart.
pub fn unpackWanted(alloc: std.mem.Allocator, zip_path: []const u8, dest: []const u8, want: *const Want, reader: Reader, editions: Editions) !Stayed {
    return unpackAll(alloc, zip_path, dest, &.{}, reader, .{ .chart = want, .editions = editions });
}

pub fn unpack(alloc: std.mem.Allocator, zip_path: []const u8, dest: []const u8, skip: []const []const u8, reader: ?Reader) !Stayed {
    return unpackAll(alloc, zip_path, dest, skip, reader, null);
}

const Wanted = struct { chart: *const Want, editions: Editions };

fn unpackAll(alloc: std.mem.Allocator, zip_path: []const u8, dest: []const u8, skip: []const []const u8, reader: ?Reader, wanted: ?Wanted) !Stayed {
    const io = std.Io.Threaded.global_single_threaded.io();
    const cwd = std.Io.Dir.cwd();
    var dir = try cwd.openDir(io, dest, .{});
    defer dir.close(io);
    var f = try cwd.openFile(io, zip_path, .{});
    defer f.close(io);
    var reader_buf: [4096]u8 = undefined;
    var fr = f.reader(io, &reader_buf);

    const beside = try stageDir(alloc, dest);
    defer alloc.free(beside);
    const own = try std.fs.path.join(alloc, &.{ beside, std.fs.path.basename(zip_path) });
    defer alloc.free(own);
    try cwd.deleteTree(io, own);
    // The last archive out takes the directory with it. Another thread's
    // archive in it keeps it.
    defer {
        cwd.deleteTree(io, own) catch {};
        cwd.deleteDir(io, beside) catch {};
    }
    try cwd.createDirPath(io, own);
    var stage = try cwd.openDir(io, own, .{ .iterate = true });
    defer stage.close(io);

    // Entry by entry. std.zip.extract stops at the first file already there,
    // and an archive may hold one name twice.
    var iter = try std.zip.Iterator.init(&fr);
    var name_buf: [std.fs.max_path_bytes]u8 = undefined;
    var entries: usize = 0;
    var unpacked: u64 = 0;
    while (try iter.next()) |entry| {
        if (wanted != null) {
            entries += 1;
            unpacked +|= entry.uncompressed_size;
            if (entries > most_entries or unpacked > most_unpacked) return error.WrongChart;
        }
        if (skip.len != 0) {
            const path = try entryName(&fr, entry, &name_buf) orelse continue;
            if (inSkippedCell(path, skip)) continue;
        }
        entry.extract(&fr, .{ .allow_backslashes = true }, &name_buf, stage) catch |e| switch (e) {
            error.PathAlreadyExists => {},
            else => return e,
        };
    }
    var cells = try cellDirs(alloc, &fr, skip);
    defer {
        for (cells.items) |c| alloc.free(c);
        cells.deinit(alloc);
    }
    if (wanted) |w| {
        if (cells.items.len != 1 or !std.mem.eql(u8, std.fs.path.basename(cells.items[0]), w.chart.name())) return error.WrongChart;
        const base = try std.fmt.allocPrintSentinel(alloc, "{s}/{s}/{s}.000", .{ own, cells.items[0], w.chart.name() }, 0);
        defer alloc.free(base);
        const has = w.editions(base.ptr) orelse return error.WrongChart;
        if (!std.meta.eql(has, w.chart.edition)) return error.WrongChart;
        if (reader) |ask| if (ask(base.ptr) != .whole) return error.WrongChart;
        try Origin.write(alloc, stage, cells.items[0], w.chart, clock.wallMs());
    }
    try reachDisk(alloc, stage);
    var stayed: Stayed = .{};
    for (cells.items) |c| {
        if (try lacksUpdate(alloc, dir, stage, c) or try isWorse(alloc, reader, dest, own, c)) {
            if (stayed.n == 0) {
                const base = std.fs.path.basename(c);
                stayed.len = @intCast(@min(base.len, stayed.room.len));
                @memcpy(stayed.room[0..stayed.len], base[0..stayed.len]);
            }
            stayed.n += 1;
            continue;
        }
        if (std.fs.path.dirname(c)) |up| try dir.createDirPath(io, up);
        // The old edition leaves by a rename too, so the cell is gone for one
        // step and not for the length of a delete. clearLeftovers brings it
        // back when the process ends in that step.
        const old = try std.fs.path.join(alloc, &.{ old_dir, c });
        defer alloc.free(old);
        try stage.createDirPath(io, std.fs.path.dirname(old).?);
        dir.rename(c, stage, old, io) catch |e| switch (e) {
            error.FileNotFound => {},
            else => return e,
        };
        try stage.rename(c, dir, c, io);
    }

    // What is in no cell's directory: every cell's exchange set holds its own
    // ENC_ROOT/CATALOG.031, and the first one stays.
    iter = try std.zip.Iterator.init(&fr);
    while (try iter.next()) |entry| {
        const path = try entryName(&fr, entry, &name_buf) orelse continue;
        if (path.len == 0 or path[path.len - 1] == '/' or inSkippedCell(path, skip)) continue;
        if (std.fs.path.dirname(path)) |up| {
            if (among(cells.items, up)) continue;
            try dir.createDirPath(io, up);
        }
        if (dir.access(io, path, .{})) |_| continue else |_| {}
        stage.rename(path, dir, path, io) catch |e| switch (e) {
            error.FileNotFound => {},
            else => return e,
        };
    }
    return stayed;
}

/// True when `cell` of `new` is the same edition as the one in `old`, and lacks an
/// update that is there. The base file never changes within an edition, and NOAA
/// never takes an update back, so the archive is an old or a broken one.
fn lacksUpdate(alloc: std.mem.Allocator, old: std.Io.Dir, new: std.Io.Dir, cell: []const u8) !bool {
    const io = std.Io.Threaded.global_single_threaded.io();
    var was = old.openDir(io, cell, .{ .iterate = true }) catch return false;
    defer was.close(io);
    var now = try new.openDir(io, cell, .{});
    defer now.close(io);
    const base = try std.fmt.allocPrint(alloc, "{s}.000", .{std.fs.path.basename(cell)});
    defer alloc.free(base);
    // An archive of updates alone has no base, and the chart would lose its own.
    const same = sameFile(was, now, base) catch |e| switch (e) {
        error.FileNotFound => if (was.access(io, base, .{})) |_| true else |_| false,
        else => return e,
    };
    if (!same) return false;
    var it = was.iterate();
    while (try it.next(io)) |e| {
        var buf: [std.fs.max_path_bytes]u8 = undefined;
        const path = std.fmt.bufPrint(&buf, "{s}/{s}", .{ std.fs.path.basename(cell), e.name }) catch continue;
        if (cellDirOf(path) == null) continue;
        now.access(io, e.name, .{}) catch return true;
    }
    return false;
}

/// True when `cell` reads worse in `new` than in `old`: a file is cut or empty, or an
/// update of a new edition is missing.
fn isWorse(alloc: std.mem.Allocator, reader: ?Reader, old: []const u8, new: []const u8, cell: []const u8) !bool {
    const ask = reader orelse return false;
    const base = try std.fmt.allocPrint(alloc, "{s}.000", .{std.fs.path.basename(cell)});
    defer alloc.free(base);
    const now = try std.fs.path.joinZ(alloc, &.{ new, cell, base });
    defer alloc.free(now);
    const reads = ask(now.ptr);
    if (reads == .whole) return false;
    const was = try std.fs.path.joinZ(alloc, &.{ old, cell, base });
    defer alloc.free(was);
    return @backingInt(reads) < @backingInt(ask(was.ptr));
}

fn sameFile(a: std.Io.Dir, b: std.Io.Dir, name: []const u8) !bool {
    const io = std.Io.Threaded.global_single_threaded.io();
    var fa = try a.openFile(io, name, .{});
    defer fa.close(io);
    var fb = try b.openFile(io, name, .{});
    defer fb.close(io);
    if ((try fa.stat(io)).size != (try fb.stat(io)).size) return false;
    var room_a: [16 * 1024]u8 = undefined;
    var room_b: [16 * 1024]u8 = undefined;
    var ra = fa.reader(io, &room_a);
    var rb = fb.reader(io, &room_b);
    while (true) {
        var ba: [4096]u8 = undefined;
        var bb: [4096]u8 = undefined;
        const n = try ra.interface.readSliceShort(&ba);
        if (n != try rb.interface.readSliceShort(&bb)) return false;
        if (n == 0) return true;
        if (!std.mem.eql(u8, ba[0..n], bb[0..n])) return false;
    }
}

/// Where an archive for `dest` is written before its cells are renamed in: a
/// directory beside it, because a scan of `dest` reads every file under it.
/// Owned by `alloc`.
pub fn stageDir(alloc: std.mem.Allocator, dest: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc, "{s}.new", .{std.mem.trimEnd(u8, dest, "/\\")});
}

/// Where a staged archive keeps the editions it replaces. No exchange set has
/// a directory of this name.
const old_dir = "old edition";

/// Put back each cell that left `dest` with no new edition in its place.
fn bringBack(alloc: std.mem.Allocator, staged: []const u8, dest: []const u8) !void {
    const io = std.Io.Threaded.global_single_threaded.io();
    const cwd = std.Io.Dir.cwd();
    var dir = try cwd.openDir(io, dest, .{});
    defer dir.close(io);
    var all = cwd.openDir(io, staged, .{ .iterate = true }) catch return;
    defer all.close(io);
    var cells: std.ArrayList([]u8) = .empty;
    defer {
        for (cells.items) |c| alloc.free(c);
        cells.deinit(alloc);
    }
    var it = all.iterate();
    while (try it.next(io)) |archive| {
        const sub = try std.fs.path.join(alloc, &.{ archive.name, old_dir });
        defer alloc.free(sub);
        var old = all.openDir(io, sub, .{ .iterate = true }) catch continue;
        defer old.close(io);
        var w = try old.walk(alloc);
        defer w.deinit();
        while (try w.next(io)) |e| {
            const cell = std.fs.path.dirname(e.path) orelse continue;
            if (e.kind != .file or among(cells.items, cell)) continue;
            const own = try alloc.dupe(u8, cell);
            errdefer alloc.free(own);
            try cells.append(alloc, own);
        }
        for (cells.items) |c| {
            if (dir.access(io, c, .{})) |_| continue else |_| {}
            if (std.fs.path.dirname(c)) |up| try dir.createDirPath(io, up);
            old.rename(c, dir, c, io) catch {};
        }
        for (cells.items) |c| alloc.free(c);
        cells.clearRetainingCapacity();
    }
}

/// Delete what a process that ended in the middle of a download left at
/// `dest`: the staged archives, and the transfers' part files. A cell whose new
/// edition was not in place yet gets its old one back. Call it with no download
/// running.
pub fn clearLeftovers(alloc: std.mem.Allocator, dest: []const u8) void {
    const io = std.Io.Threaded.global_single_threaded.io();
    const cwd = std.Io.Dir.cwd();
    if (stageDir(alloc, dest)) |p| {
        defer alloc.free(p);
        // With an old edition still in it, the directory stays.
        if (bringBack(alloc, p, dest)) |_| cwd.deleteTree(io, p) catch {} else |_| {}
    } else |_| {}
    var dir = cwd.openDir(io, dest, .{ .iterate = true }) catch return;
    defer dir.close(io);
    var it = dir.iterate();
    while (it.next(io) catch null) |e| {
        if (e.kind == .file and std.mem.endsWith(u8, e.name, ".zip.part")) dir.deleteFile(io, e.name) catch {};
    }
}

/// Wait until the files under `dir` are on the disk. A rename can reach the
/// disk before the bytes it names, so a boat that switches the power off
/// would find whole names on empty files.
fn reachDisk(alloc: std.mem.Allocator, dir: std.Io.Dir) !void {
    const io = std.Io.Threaded.global_single_threaded.io();
    if (@import("builtin").os.tag == .linux) {
        // One call for a district's thousands of files.
        if (std.os.linux.errno(std.os.linux.syncfs(dir.handle)) == .SUCCESS) return;
    }
    var w = try dir.walk(alloc);
    defer w.deinit();
    while (try w.next(io)) |e| {
        if (e.kind != .file) continue;
        var f = try dir.openFile(io, e.path, .{ .mode = .read_write });
        defer f.close(io);
        try f.sync(io);
    }
}

/// Every cell directory this archive holds a cell file for. Free each and the
/// list with `alloc`.
fn cellDirs(alloc: std.mem.Allocator, fr: *std.Io.File.Reader, skip: []const []const u8) !std.ArrayList([]u8) {
    var cells: std.ArrayList([]u8) = .empty;
    errdefer {
        for (cells.items) |c| alloc.free(c);
        cells.deinit(alloc);
    }
    var iter = try std.zip.Iterator.init(fr);
    var name_buf: [std.fs.max_path_bytes]u8 = undefined;
    while (try iter.next()) |entry| {
        const path = try entryName(fr, entry, &name_buf) orelse continue;
        const cell = cellDirOf(path) orelse continue;
        if (inSkippedCell(path, skip) or among(cells.items, cell)) continue;
        const own = try alloc.dupe(u8, cell);
        errdefer alloc.free(own);
        try cells.append(alloc, own);
    }
    return cells;
}

fn among(cells: []const []u8, path: []const u8) bool {
    for (cells) |c| {
        if (std.mem.eql(u8, c, path)) return true;
    }
    return false;
}

/// The cell directory that holds an exchange set entry, or null when the
/// entry is not a cell file.
///
/// A cell file is `<NAME>.<nnn>`, the base at 000 and each update after it, in
/// a directory named for the cell: `ENC_ROOT/US5MD1MC/US5MD1MC.000`. The shared
/// `ENC_ROOT/CATALOG.031` and anything else that is not in a directory of its
/// own name is left alone.
fn cellDirOf(path: []const u8) ?[]const u8 {
    const slash = std.mem.lastIndexOfScalar(u8, path, '/') orelse return null;
    const file = path[slash + 1 ..];
    const parent = path[0..slash];
    const dir_name = parent[(if (std.mem.lastIndexOfScalar(u8, parent, '/')) |i| i + 1 else 0)..];
    if (file.len < 5 or file[file.len - 4] != '.') return null;
    for (file[file.len - 3 ..]) |ch| {
        if (!std.ascii.isDigit(ch)) return null;
    }
    const stem = file[0 .. file.len - 4];
    if (dir_name.len == 0 or !std.mem.eql(u8, stem, dir_name)) return null;
    return parent;
}

/// The name of a zip entry, with forward slashes. Null when it does not fit
/// `buf`.
fn entryName(fr: *std.Io.File.Reader, entry: std.zip.Iterator.Entry, buf: []u8) !?[]u8 {
    if (entry.filename_len > buf.len) return null;
    const path = buf[0..entry.filename_len];
    try fr.seekTo(entry.header_zip_offset + @sizeOf(std.zip.CentralDirectoryFileHeader));
    try fr.interface.readSliceAll(path);
    std.mem.replaceScalar(u8, path, '\\', '/');
    return path;
}

/// True when `path` is in the directory of a cell named in `skip`.
fn inSkippedCell(path: []const u8, skip: []const []const u8) bool {
    if (skip.len == 0) return false;
    const slash = std.mem.lastIndexOfScalar(u8, path, '/') orelse return false;
    const parent = path[0..slash];
    const cell = parent[(if (std.mem.lastIndexOfScalar(u8, parent, '/')) |i| i + 1 else 0)..];
    return noaa.isHeld(skip, cell);
}

/// Create a directory and every parent it needs.
pub fn makeDir(path: []const u8) !void {
    const io = std.Io.Threaded.global_single_threaded.io();
    try std.Io.Dir.cwd().createDirPath(io, path);
}

// ---- tests ----------------------------------------------------------------

const testing = std.testing;

/// One file in a zip a test builds.
pub const TestEntry = struct { name: []const u8, data: []const u8 };

/// A zip of stored entries, in the layout of an exchange set, for tests.
/// Owned by `alloc`.
pub fn testZip(alloc: std.mem.Allocator, entries: []const TestEntry) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    const offsets = try alloc.alloc(u32, entries.len);
    defer alloc.free(offsets);
    const put16 = struct {
        fn f(a: std.mem.Allocator, o: *std.ArrayList(u8), v: u16) !void {
            var b: [2]u8 = undefined;
            std.mem.writeInt(u16, &b, v, .little);
            try o.appendSlice(a, &b);
        }
    }.f;
    const put32 = struct {
        fn f(a: std.mem.Allocator, o: *std.ArrayList(u8), v: u32) !void {
            var b: [4]u8 = undefined;
            std.mem.writeInt(u32, &b, v, .little);
            try o.appendSlice(a, &b);
        }
    }.f;
    for (entries, 0..) |e, i| {
        offsets[i] = @intCast(out.items.len);
        const crc = std.hash.Crc32.hash(e.data);
        try put32(alloc, &out, 0x04034b50);
        try put16(alloc, &out, 20); // version needed
        try put16(alloc, &out, 0); // flags
        try put16(alloc, &out, 0); // stored
        try put16(alloc, &out, 0); // time
        try put16(alloc, &out, 0x21); // date
        try put32(alloc, &out, crc);
        try put32(alloc, &out, @intCast(e.data.len));
        try put32(alloc, &out, @intCast(e.data.len));
        try put16(alloc, &out, @intCast(e.name.len));
        try put16(alloc, &out, 0);
        try out.appendSlice(alloc, e.name);
        try out.appendSlice(alloc, e.data);
    }
    const cd_start: u32 = @intCast(out.items.len);
    for (entries, 0..) |e, i| {
        try put32(alloc, &out, 0x02014b50);
        try put16(alloc, &out, 20); // made by
        try put16(alloc, &out, 20); // needed
        try put16(alloc, &out, 0);
        try put16(alloc, &out, 0);
        try put16(alloc, &out, 0);
        try put16(alloc, &out, 0x21);
        try put32(alloc, &out, std.hash.Crc32.hash(e.data));
        try put32(alloc, &out, @intCast(e.data.len));
        try put32(alloc, &out, @intCast(e.data.len));
        try put16(alloc, &out, @intCast(e.name.len));
        try put16(alloc, &out, 0); // extra
        try put16(alloc, &out, 0); // comment
        try put16(alloc, &out, 0); // disk
        try put16(alloc, &out, 0); // internal attributes
        try put32(alloc, &out, 0); // external attributes
        try put32(alloc, &out, offsets[i]);
        try out.appendSlice(alloc, e.name);
    }
    const cd_size: u32 = @as(u32, @intCast(out.items.len)) - cd_start;
    try put32(alloc, &out, 0x06054b50);
    try put16(alloc, &out, 0);
    try put16(alloc, &out, 0);
    try put16(alloc, &out, @intCast(entries.len));
    try put16(alloc, &out, @intCast(entries.len));
    try put32(alloc, &out, cd_size);
    try put32(alloc, &out, cd_start);
    try put16(alloc, &out, 0);
    return out.toOwnedSlice(alloc);
}

fn exists(path: []const u8) bool {
    const io = std.Io.Threaded.global_single_threaded.io();
    std.Io.Dir.cwd().access(io, path, .{}) catch return false;
    return true;
}

test "a cell directory is named for the cell it holds" {
    try testing.expectEqualStrings("ENC_ROOT/US5MD1MC", cellDirOf("ENC_ROOT/US5MD1MC/US5MD1MC.000").?);
    try testing.expectEqualStrings("05CGD_ENCs/ENC_ROOT/US5MD1MC", cellDirOf("05CGD_ENCs/ENC_ROOT/US5MD1MC/US5MD1MC.012").?);
    try testing.expect(cellDirOf("ENC_ROOT/CATALOG.031") == null);
    try testing.expect(cellDirOf("ENC_ROOT/US5MD1MC/US5MD1MC.TXT") == null);
    try testing.expect(cellDirOf("ENC_ROOT/US5MD1MC/README.000") == null);
    try testing.expect(cellDirOf("US5MD1MC.000") == null);
}

test "a reissued cell replaces the edition already unpacked" {
    const alloc = testing.allocator;
    const io = std.Io.Threaded.global_single_threaded.io();
    const dest = "/tmp/lookout-noaa-reissue";
    std.Io.Dir.cwd().deleteTree(io, dest) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, dest) catch {};
    try makeDir(dest);

    const first = try testZip(alloc, &.{
        .{ .name = "ENC_ROOT/CATALOG.031", .data = "catalog 27" },
        .{ .name = "ENC_ROOT/US5MD1MC/US5MD1MC.000", .data = "edition 27" },
        .{ .name = "ENC_ROOT/US5MD1MC/US5MD1MC.001", .data = "update 27.1" },
        .{ .name = "ENC_ROOT/US5MD1MD/US5MD1MD.000", .data = "neighbour" },
    });
    defer alloc.free(first);
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = dest ++ "/a.zip", .data = first });
    _ = try unpack(alloc, dest ++ "/a.zip", dest, &.{}, null);

    // The reissue has a new base and no update files.
    const second = try testZip(alloc, &.{
        .{ .name = "ENC_ROOT/CATALOG.031", .data = "catalog 28" },
        .{ .name = "ENC_ROOT/US5MD1MC/US5MD1MC.000", .data = "edition 28" },
    });
    defer alloc.free(second);
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = dest ++ "/b.zip", .data = second });
    _ = try unpack(alloc, dest ++ "/b.zip", dest, &.{}, null);

    const base = try std.Io.Dir.cwd().readFileAlloc(io, dest ++ "/ENC_ROOT/US5MD1MC/US5MD1MC.000", alloc, .limited(1 << 20));
    defer alloc.free(base);
    try testing.expectEqualStrings("edition 28", base);
    // The old edition's update file is deleted with it.
    try testing.expect(!exists(dest ++ "/ENC_ROOT/US5MD1MC/US5MD1MC.001"));
    // A cell missing from the reissue is untouched.
    try testing.expect(exists(dest ++ "/ENC_ROOT/US5MD1MD/US5MD1MD.000"));
}

test "a cell that comes without an update leaves the one on the disk" {
    const alloc = testing.allocator;
    const io = std.Io.Threaded.global_single_threaded.io();
    const dest = "/tmp/lookout-noaa-lacks";
    std.Io.Dir.cwd().deleteTree(io, dest) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, dest) catch {};
    try makeDir(dest);
    const base = "ENC_ROOT/US5MD1MC/US5MD1MC.";
    const other: TestEntry = .{ .name = "ENC_ROOT/US5MD1MD/US5MD1MD.000", .data = "neighbour" };
    const one: TestEntry = .{ .name = base ++ "000", .data = "edition 27" };
    const up1: TestEntry = .{ .name = base ++ "001", .data = "update 1" };
    const up2: TestEntry = .{ .name = base ++ "002", .data = "update 2" };
    const up3: TestEntry = .{ .name = base ++ "003", .data = "update 3" };
    const next: TestEntry = .{ .name = base ++ "000", .data = "edition 28" };
    // What comes, how many of its cells lack an update, and the updates after it.
    const steps = [_]struct { []const TestEntry, u32, *const [3]u8 }{
        .{ &.{ one, up2 }, 0, "-2-" }, // the first one: a chart with a gap is better than none
        .{ &.{ one, up1, up2 }, 0, "12-" },
        .{ &.{ one, up2, other }, 1, "12-" }, // a gap
        .{ &.{ one, up1 }, 1, "12-" }, // an older one
        .{ &.{ up1, up2 }, 1, "12-" }, // no base
        .{ &.{ one, up1, up2, up3 }, 0, "123" },
        .{ &.{next}, 0, "---" },
    };
    for (steps) |s| {
        const zip = try testZip(alloc, s[0]);
        defer alloc.free(zip);
        try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = dest ++ "/a.zip", .data = zip });
        try testing.expectEqual(s[1], (try unpack(alloc, dest ++ "/a.zip", dest, &.{}, null)).n);
        var have = "---".*;
        for (&have, [_][]const u8{ "001", "002", "003" }, "123") |*h, ext, n| {
            const path = try std.mem.concat(alloc, u8, &.{ dest, "/", base, ext });
            defer alloc.free(path);
            if (exists(path)) h.* = n;
        }
        try testing.expectEqualStrings(s[2], &have);
        try testing.expect(exists(dest ++ "/" ++ base ++ "000"));
    }
    // The neighbour in the archive with the gap came in.
    try testing.expect(exists(dest ++ "/ENC_ROOT/US5MD1MD/US5MD1MD.000"));
}

/// A stand-in for the engine: a base with BAD in it does not open, and an update with it
/// is left out.
fn withoutBad(path: [*:0]const u8) Reads {
    const io = std.Io.Threaded.global_single_threaded.io();
    const base = std.mem.span(path);
    std.Io.Dir.cwd().access(io, base, .{}) catch return .not;
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    for ([_][]const u8{ "000", "001" }, [_]Reads{ .not, .part }) |ext, bad| {
        const file = std.fmt.bufPrint(&buf, "{s}{s}", .{ base[0 .. base.len - 3], ext }) catch return .not;
        const text = std.Io.Dir.cwd().readFileAlloc(io, file, testing.allocator, .limited(1 << 20)) catch continue;
        defer testing.allocator.free(text);
        if (std.mem.indexOf(u8, text, "BAD") != null) return bad;
    }
    return .whole;
}

test "a cell that reads worse than the one on the disk never replaces it" {
    const alloc = testing.allocator;
    const io = std.Io.Threaded.global_single_threaded.io();
    const dest = "/tmp/lookout-noaa-worse";
    std.Io.Dir.cwd().deleteTree(io, dest) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, dest) catch {};
    try makeDir(dest);
    const base = "ENC_ROOT/US5MD1MC/US5MD1MC.";
    // The base, the update, how many stay behind, and the base after it.
    for ([_]struct { []const u8, []const u8, u32, []const u8 }{
        .{ "BAD first", "one", 0, "BAD first" }, // a bad chart is all there is
        .{ "BAD again", "one", 0, "BAD again" },
        .{ "edition 26", "BAD", 0, "edition 26" }, // it opens, so it is better
        .{ "BAD cut", "one", 1, "edition 26" },
        .{ "edition 27", "one", 0, "edition 27" },
        .{ "edition 27", "BAD", 1, "edition 27" },
        .{ "BAD cut", "one", 1, "edition 27" },
        .{ "edition 28", "BAD", 1, "edition 27" },
        .{ "edition 28", "one", 0, "edition 28" },
    }) |s| {
        const zip = try testZip(alloc, &.{ .{ .name = base ++ "000", .data = s[0] }, .{ .name = base ++ "001", .data = s[1] } });
        defer alloc.free(zip);
        try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = dest ++ "/a.zip", .data = zip });
        const stayed = try unpack(alloc, dest ++ "/a.zip", dest, &.{}, withoutBad);
        try testing.expectEqual(s[2], stayed.n);
        try testing.expectEqualStrings(if (s[2] > 0) "US5MD1MC" else "", stayed.name());
        const there = try std.Io.Dir.cwd().readFileAlloc(io, dest ++ "/" ++ base ++ "000", alloc, .limited(1 << 20));
        defer alloc.free(there);
        try testing.expectEqualStrings(s[3], there);
    }
}

test "an archive that breaks off leaves the edition on the disk whole" {
    const alloc = testing.allocator;
    const io = std.Io.Threaded.global_single_threaded.io();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const dest = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/NOAA", .{tmp.sub_path});
    defer alloc.free(dest);
    const path = try std.fmt.allocPrint(alloc, "{s}/a.zip.part", .{dest});
    defer alloc.free(path);
    try makeDir(dest);
    const cwd = std.Io.Dir.cwd();

    const first = try testZip(alloc, &.{
        .{ .name = "ENC_ROOT/US5MD1MC/US5MD1MC.000", .data = "edition 27" },
        .{ .name = "ENC_ROOT/US5MD1MC/US5MD1MC.001", .data = "update 1" },
    });
    defer alloc.free(first);
    try cwd.writeFile(io, .{ .sub_path = path, .data = first });
    _ = try unpack(alloc, path, dest, &.{}, null);

    // The second file of the reissue has a local header that is no header.
    const second = try testZip(alloc, &.{
        .{ .name = "ENC_ROOT/US5MD1MC/US5MD1MC.000", .data = "edition 28" },
        .{ .name = "ENC_ROOT/US5MD1MC/US5MD1MC.001", .data = "update 9" },
    });
    defer alloc.free(second);
    second[std.mem.indexOfPos(u8, second, 4, "PK\x03\x04").?] = 'x';
    try cwd.writeFile(io, .{ .sub_path = path, .data = second });
    if (unpack(alloc, path, dest, &.{}, null)) |_| return error.TestUnexpectedResult else |_| {}

    var buf: [32]u8 = undefined;
    try testing.expectEqualStrings("edition 27", try tmp.dir.readFile(io, "NOAA/ENC_ROOT/US5MD1MC/US5MD1MC.000", &buf));
    try testing.expectEqualStrings("update 1", try tmp.dir.readFile(io, "NOAA/ENC_ROOT/US5MD1MC/US5MD1MC.001", &buf));
    // And nothing half is left, beside it or in it.
    try testing.expectError(error.FileNotFound, tmp.dir.access(io, "NOAA.new", .{}));
}

test "what a process left in the middle of a download goes, and the charts stay" {
    const alloc = testing.allocator;
    const io = std.Io.Threaded.global_single_threaded.io();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const dest = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/NOAA", .{tmp.sub_path});
    defer alloc.free(dest);
    try tmp.dir.createDirPath(io, "NOAA/ENC_ROOT/US5MD1MC");
    try tmp.dir.createDirPath(io, "NOAA.new/05CGD_ENCs.zip.part/ENC_ROOT/US5MD1BC");
    for ([_][]const u8{ "NOAA/ENC_ROOT/US5MD1MC/US5MD1MC.000", "NOAA/05CGD_ENCs.zip.part", "NOAA.new/05CGD_ENCs.zip.part/ENC_ROOT/US5MD1BC/US5MD1BC.000" }) |p|
        try tmp.dir.writeFile(io, .{ .sub_path = p, .data = "x" });

    clearLeftovers(alloc, dest);

    try tmp.dir.access(io, "NOAA/ENC_ROOT/US5MD1MC/US5MD1MC.000", .{});
    try testing.expectError(error.FileNotFound, tmp.dir.access(io, "NOAA/05CGD_ENCs.zip.part", .{}));
    try testing.expectError(error.FileNotFound, tmp.dir.access(io, "NOAA.new", .{}));
}

test "a cell that ended between its two editions gets the old one back" {
    const alloc = testing.allocator;
    const io = std.Io.Threaded.global_single_threaded.io();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const dest = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/NOAA", .{tmp.sub_path});
    defer alloc.free(dest);
    // US5MD1MC has its new edition already, and US5MD1BC has none.
    const files = [_][2][]const u8{
        .{ "NOAA/ENC_ROOT/US5MD1MC", "US5MD1MC.000" },
        .{ "NOAA.new/a.zip.part/" ++ old_dir ++ "/ENC_ROOT/US5MD1MC", "US5MD1MC.001" },
        .{ "NOAA.new/a.zip.part/" ++ old_dir ++ "/ENC_ROOT/US5MD1BC", "US5MD1BC.000" },
        .{ "NOAA.new/a.zip.part/ENC_ROOT/US5MD1BC", "US5MD1BC.000" },
    };
    for (files) |f| {
        try tmp.dir.createDirPath(io, f[0]);
        const path = try std.fs.path.join(alloc, &.{ f[0], f[1] });
        defer alloc.free(path);
        try tmp.dir.writeFile(io, .{ .sub_path = path, .data = if (std.mem.indexOf(u8, path, old_dir) != null) "old" else "new" });
    }

    clearLeftovers(alloc, dest);

    var buf: [8]u8 = undefined;
    try testing.expectEqualStrings("new", try tmp.dir.readFile(io, "NOAA/ENC_ROOT/US5MD1MC/US5MD1MC.000", &buf));
    try testing.expectError(error.FileNotFound, tmp.dir.access(io, "NOAA/ENC_ROOT/US5MD1MC/US5MD1MC.001", .{}));
    try testing.expectEqualStrings("old", try tmp.dir.readFile(io, "NOAA/ENC_ROOT/US5MD1BC/US5MD1BC.000", &buf));
    try testing.expectError(error.FileNotFound, tmp.dir.access(io, "NOAA.new", .{}));
}

test "a broken note of where a chart came from counts as none" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.Io.Threaded.global_single_threaded.io();
    var room: [128]u8 = undefined;
    const dir = try std.fmt.bufPrint(&room, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    const h = comptime std.fmt.bytesToHex(@as([32]u8, @splat(0xab)), .lower);
    const good = "1 " ++ h ++ " " ++ h ++ " 8 1 1767000000\n";
    try std.testing.expect(Origin.read(dir) == null);
    try tmp.dir.writeFile(io, .{ .sub_path = Origin.file, .data = good });
    try std.testing.expectEqual(Origin{ .hash = @splat(0xab), .root = @splat(0xab), .edition = .{ .edition = 8, .update = 1 }, .at = 1767000000 }, Origin.read(dir).?);
    for ([_][]const u8{
        "",
        "2" ++ good[1..],
        good[0 .. good.len - 1],
        good[0 .. good.len - 1] ++ " 5\n",
        "1 " ++ h ++ " " ++ h ++ " 8 1\n",
        "1 " ++ h ++ " " ++ h[2..] ++ " 8 1 1767000000\n",
        "1 " ++ h ++ " " ++ h ++ " 8 -1 1767000000\n",
        good ++ @as([300]u8, @splat('x')) ++ "\n",
    }) |bad| {
        try tmp.dir.writeFile(io, .{ .sub_path = Origin.file, .data = bad });
        try std.testing.expect(Origin.read(dir) == null);
    }
}
