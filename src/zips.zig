//! The open ZIP files of the charts that draw from them. A ZIP is listed one time, and
//! the charts of it open from that list, on some threads at once.
//!
//! The list is made again when the file changed. It holds the names of the entries,
//! and no file stays open.

const std = @import("std");
const cc = @import("c.zig").c;
const bake = @import("shell/bake.zig");
const Lock = @import("lock.zig").Lock;
const clock = @import("clock.zig");

const gpa = std.heap.c_allocator;

const Held = struct {
    path: []u8,
    zip: *cc.tile57_zip,
    state: State,
    /// How many threads open a chart of it now, and one for its place on the list.
    uses: usize,

    fn drop(h: *Held) void {
        h.uses -= 1;
        if (h.uses > 0) return;
        cc.tile57_zip_close(h.zip);
        gpa.free(h.path);
        gpa.destroy(h);
    }
};

/// The file as it was when it was listed
const State = struct { size: u64, changed: i96, inode: std.Io.File.INode };

var mu: Lock = .{};
/// The last ones that were asked for, the newest first
var held: [8]?*Held = @splat(null);

/// A chart can need 256 MB while it opens, so only this many do that together.
const most = 4;
var lanes: [most]Lock = @splat(.{});
var next: std.atomic.Value(usize) = .init(0);

/// The archive and the entry of a chart in a ZIP, or null for a file on the disk
pub fn split(path: []const u8) ?bake.Inside {
    return bake.inside(path, isFolder);
}

fn isFolder(path: []const u8) bool {
    const io = std.Io.Threaded.global_single_threaded.io();
    const st = std.Io.Dir.cwd().statFile(io, path, .{}) catch return false;
    return st.kind == .directory;
}

/// True for a chart in a ZIP.
pub fn holds(path: []const u8) bool {
    return split(path) != null;
}

/// The chart at `path`, which `bake.pathInside` made. Null with the reason in `err`.
pub fn open(path: [:0]const u8, err: *cc.tile57_error) ?*cc.tile57_chart {
    const at = split(path) orelse return null;
    const lane = &lanes[next.fetchAdd(1, .monotonic) % most];
    lane.lock();
    defer lane.unlock();
    const h = take(at.archive, err) orelse return null;
    defer {
        mu.lock();
        h.drop();
        mu.unlock();
    }
    var chart: ?*cc.tile57_chart = null;
    // The entry is the end of `path`, so it has the zero at its end.
    const entry: [*:0]const u8 = path[path.len - at.entry.len ..].ptr;
    if (cc.tile57_zip_open_tiles(h.zip, entry, &chart, err) != cc.TILE57_OK) return null;
    return chart;
}

fn take(archive: []const u8, err: *cc.tile57_error) ?*Held {
    mu.lock();
    defer mu.unlock();
    const now = stateOf(archive);
    var at: usize = held.len - 1;
    for (held, 0..) |slot, i| {
        const h = slot orelse {
            at = @min(at, i);
            break;
        };
        if (!std.mem.eql(u8, h.path, archive)) continue;
        at = i;
        if (now == null or !std.meta.eql(h.state, now.?)) break;
        toFront(i);
        h.uses += 1;
        return h;
    }
    const own = gpa.dupeSentinel(u8, archive, 0) catch return null;
    var zip: ?*cc.tile57_zip = null;
    if (cc.tile57_zip_open(own.ptr, &zip, err) != cc.TILE57_OK) {
        gpa.free(own);
        return null;
    }
    const h = gpa.create(Held) catch {
        cc.tile57_zip_close(zip);
        gpa.free(own);
        return null;
    };
    h.* = .{ .path = own, .zip = zip.?, .state = now orelse .{ .size = 0, .changed = 0, .inode = 0 }, .uses = 2 };
    if (held[at]) |old| old.drop();
    held[at] = h;
    toFront(at);
    return h;
}

fn toFront(i: usize) void {
    const h = held[i];
    std.mem.copyBackwards(?*Held, held[1 .. i + 1], held[0..i]);
    held[0] = h;
}

fn stateOf(path: []const u8) ?State {
    const io = std.Io.Threaded.global_single_threaded.io();
    const st = std.Io.Dir.cwd().statFile(io, path, .{}) catch return null;
    return .{ .size = st.size, .changed = st.mtime.nanoseconds, .inode = st.inode };
}

/// A text or a picture of a chart has some kilobytes.
const most_file = 64 << 20;
var made: std.atomic.Value(u32) = .init(0);

/// The text or the picture `name` of the charts in the folder `at`, on the disk or in a ZIP.
/// The case of the letters does not count. `root` is a folder for a moment, as an entry comes
/// out of a ZIP into a file. The caller frees the bytes with `alloc`.
pub fn file(alloc: std.mem.Allocator, root: []const u8, at: []const u8, name: []const u8) !?[]u8 {
    const base = name[if (std.mem.lastIndexOfAny(u8, name, "/\\")) |i| i + 1 else 0..];
    if (mimeOf(base) == null) return null;
    const io = std.Io.Threaded.global_single_threaded.io();
    // A chart at the top of the archive has no folder.
    const in = split(at) orelse if (bake.isArchive(at) and !isFolder(at)) bake.Inside{ .archive = at, .entry = "" } else {
        var dir = std.Io.Dir.cwd().openDir(io, at, .{ .iterate = true }) catch return null;
        defer dir.close(io);
        var it = dir.iterate();
        while (try it.next(io)) |e| {
            if (e.kind == .file and std.ascii.eqlIgnoreCase(e.name, base)) return try dir.readFileAlloc(io, e.name, alloc, .limited(most_file));
        }
        return null;
    };
    if (root.len == 0) return null;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const archive = try a.dupeSentinel(u8, in.archive, 0);
    var out: [*c]u8 = null;
    var len: usize = 0;
    if (cc.tile57_zip_list(archive.ptr, &out, &len, null) != cc.TILE57_OK or out == null) return null;
    defer cc.tile57_free(out);
    // An old Windows program writes an ö as one byte, and that one name would cost all others.
    readable(out[0..len]);
    const Entry = struct { name: []const u8, size: u64 };
    for (try std.json.parseFromSliceLeaky([]Entry, a, out[0..len], .{ .ignore_unknown_fields = true })) |e| {
        if (e.size > most_file or !std.ascii.eqlIgnoreCase(std.fs.path.basenamePosix(e.name), base) or
            !std.mem.eql(u8, std.fs.path.dirnamePosix(e.name) orelse "", in.entry)) continue;
        // Two windows, or two programs, do not take the file of each other.
        const to = try std.fmt.allocPrintSentinel(a, "{s}/text-{x}-{d}", .{ root, @as(u64, @bitCast(clock.ticksMs())), made.fetchAdd(1, .monotonic) }, 0);
        const from = try a.dupeSentinel(u8, e.name, 0);
        defer std.Io.Dir.cwd().deleteFile(io, to) catch {};
        var n: u32 = 0;
        var err: cc.tile57_error = undefined;
        if (cc.tile57_zip_extract(archive.ptr, &[_][*c]const u8{from.ptr}, &[_][*c]const u8{to.ptr}, 1, null, null, &n, &err) != cc.TILE57_OK or n != 1) return null;
        return try std.Io.Dir.cwd().readFileAlloc(io, to, alloc, .limited(most_file));
    }
    return null;
}

/// What a text or a picture beside a chart is, or null for each other file
pub fn mimeOf(name: []const u8) ?[:0]const u8 {
    for ([_][2][:0]const u8{ .{ ".txt", "text/plain" }, .{ ".png", "image/png" }, .{ ".jpg", "image/jpeg" }, .{ ".jpeg", "image/jpeg" }, .{ ".tif", "image/tiff" }, .{ ".tiff", "image/tiff" } }) |k| {
        if (std.ascii.eqlIgnoreCase(std.fs.path.extension(name), k[0])) return k[1];
    }
    return null;
}

/// Puts a ? for each byte that is no UTF-8.
fn readable(text: []u8) void {
    var i: usize = 0;
    while (i < text.len) {
        const n = std.unicode.utf8ByteSequenceLength(text[i]) catch 0;
        if (n > 0 and i + n <= text.len and std.unicode.utf8ValidateSlice(text[i..][0..n])) {
            i += n;
            continue;
        }
        text[i] = '?';
        i += 1;
    }
}

test "a folder whose name ends in .zip holds files" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(t.io, "folder.zip");
    try tmp.dir.writeFile(t.io, .{ .sub_path = "file.zip", .data = "a" });
    for ([_][]const u8{ "folder.zip", "file.zip", "gone.zip" }, [_]bool{ false, true, true }) |name, want| {
        var buf: [128]u8 = undefined;
        const path = try std.fmt.bufPrint(&buf, ".zig-cache/tmp/{s}/{s}/US5MD1MC.000", .{ tmp.sub_path, name });
        try t.expectEqual(want, holds(path));
    }
}

test "the text of a chart is the file beside it with that name, and no other file" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(t.io, "in");
    try tmp.dir.writeFile(t.io, .{ .sub_path = "in/us348MDE.txt", .data = "a caution" });
    try tmp.dir.writeFile(t.io, .{ .sub_path = "in/US5MD1MC.000", .data = "a chart" });
    try tmp.dir.writeFile(t.io, .{ .sub_path = "OUT.TXT", .data = "of another folder" });
    var buf: [128]u8 = undefined;
    const at = try std.fmt.bufPrint(&buf, ".zig-cache/tmp/{s}/in", .{tmp.sub_path});
    for ([_][]const u8{ "US348MDE.TXT", "US5MD12M\\US348MDE.TXT" }) |name| {
        const got = (try file(t.allocator, "", at, name)).?;
        defer t.allocator.free(got);
        try t.expectEqualStrings("a caution", got);
    }
    for ([_][]const u8{ "US5MD1MC.000", "OUT.TXT", "../OUT.TXT", "", "." }) |name| try t.expectEqual(null, try file(t.allocator, "", at, name));
}

test "one name that is no UTF-8 leaves the other names as they are" {
    var list = "[{\"name\":\"H\xf6he.TXT\",\"size\":1},{\"name\":\"H\xc3\xb6he.TXT\",\"size\":2},{\"name\":\"A.TXT\xc3".*;
    readable(&list);
    try std.testing.expectEqualStrings("[{\"name\":\"H?he.TXT\",\"size\":1},{\"name\":\"H\xc3\xb6he.TXT\",\"size\":2},{\"name\":\"A.TXT?", &list);
}
