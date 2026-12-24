//! Unpacking an ENC exchange set zip into a directory, so the directory is
//! an ordinary ENC_ROOT. It has no service and opens no socket. The NOAA
//! download calls it once a transfer is on disk.

const std = @import("std");
const noaa = @import("noaa.zig");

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
pub fn unpack(alloc: std.mem.Allocator, zip_path: []const u8, dest: []const u8, skip: []const []const u8) !void {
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
    while (try iter.next()) |entry| {
        if (skip.len != 0) {
            const path = try entryName(&fr, entry, &name_buf) orelse continue;
            if (inSkippedCell(path, skip)) continue;
        }
        entry.extract(&fr, .{ .allow_backslashes = true }, &name_buf, stage) catch |e| switch (e) {
            error.PathAlreadyExists => {},
            else => return e,
        };
    }
    try reachDisk(alloc, stage);

    var cells = try cellDirs(alloc, &fr, skip);
    defer {
        for (cells.items) |c| alloc.free(c);
        cells.deinit(alloc);
    }
    for (cells.items, 0..) |c, i| {
        if (std.fs.path.dirname(c)) |up| try dir.createDirPath(io, up);
        // The old edition leaves by a rename too, so the cell is gone for one
        // step and not for the length of a delete.
        var old_buf: [32]u8 = undefined;
        const old = std.fmt.bufPrint(&old_buf, "old-{d}", .{i}) catch unreachable;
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
}

/// Where an archive for `dest` is written before its cells are renamed in: a
/// directory beside it, because a scan of `dest` reads every file under it.
/// Owned by `alloc`.
pub fn stageDir(alloc: std.mem.Allocator, dest: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc, "{s}.new", .{std.mem.trimEnd(u8, dest, "/\\")});
}

/// Delete what a process that ended in the middle of a download left at
/// `dest`: the staged archives, and the transfers' part files. Call it with
/// no download running.
pub fn clearLeftovers(alloc: std.mem.Allocator, dest: []const u8) void {
    const io = std.Io.Threaded.global_single_threaded.io();
    const cwd = std.Io.Dir.cwd();
    if (stageDir(alloc, dest)) |p| {
        defer alloc.free(p);
        cwd.deleteTree(io, p) catch {};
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
    try unpack(alloc, dest ++ "/a.zip", dest, &.{});

    // The reissue has a new base and no update files.
    const second = try testZip(alloc, &.{
        .{ .name = "ENC_ROOT/CATALOG.031", .data = "catalog 28" },
        .{ .name = "ENC_ROOT/US5MD1MC/US5MD1MC.000", .data = "edition 28" },
    });
    defer alloc.free(second);
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = dest ++ "/b.zip", .data = second });
    try unpack(alloc, dest ++ "/b.zip", dest, &.{});

    const base = try std.Io.Dir.cwd().readFileAlloc(io, dest ++ "/ENC_ROOT/US5MD1MC/US5MD1MC.000", alloc, .limited(1 << 20));
    defer alloc.free(base);
    try testing.expectEqualStrings("edition 28", base);
    // The old edition's update file is deleted with it.
    try testing.expect(!exists(dest ++ "/ENC_ROOT/US5MD1MC/US5MD1MC.001"));
    // A cell missing from the reissue is untouched.
    try testing.expect(exists(dest ++ "/ENC_ROOT/US5MD1MD/US5MD1MD.000"));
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
    try unpack(alloc, path, dest, &.{});

    // The second file of the reissue has a local header that is no header.
    const second = try testZip(alloc, &.{
        .{ .name = "ENC_ROOT/US5MD1MC/US5MD1MC.000", .data = "edition 28" },
        .{ .name = "ENC_ROOT/US5MD1MC/US5MD1MC.001", .data = "update 9" },
    });
    defer alloc.free(second);
    second[std.mem.indexOfPos(u8, second, 4, "PK\x03\x04").?] = 'x';
    try cwd.writeFile(io, .{ .sub_path = path, .data = second });
    if (unpack(alloc, path, dest, &.{})) |_| return error.TestUnexpectedResult else |_| {}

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
