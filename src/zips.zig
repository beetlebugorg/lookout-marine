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

/// The texts and pictures of the charts in the folder `path` of a ZIP, as files in a
/// folder under `root`. The library reads them only there. Null when there are none.
/// The caller frees the name of the folder, and deletes the folder.
pub fn texts(alloc: std.mem.Allocator, root: []const u8, path: []const u8) !?[:0]u8 {
    // A chart at the top of the archive has no folder.
    const top: bake.Inside = .{ .archive = path, .entry = "" };
    const at = split(path) orelse if (bake.isArchive(path)) top else return null;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const archive = try a.dupeSentinel(u8, at.archive, 0);
    var out: [*c]u8 = null;
    var len: usize = 0;
    if (cc.tile57_zip_list(archive.ptr, &out, &len, null) != cc.TILE57_OK or out == null) return null;
    defer cc.tile57_free(out);
    const Entry = struct { name: []const u8, size: u64 };
    const list = try std.json.parseFromSliceLeaky([]Entry, a, out[0..len], .{ .ignore_unknown_fields = true });

    var hash: std.hash.Wyhash = .init(0);
    hash.update(path);
    if (stateOf(at.archive)) |s| hash.update(std.mem.asBytes(&[2]i128{ s.size, s.changed }));
    // Two windows, or two programs, do not delete the files of each other.
    const one = made.fetchAdd(1, .monotonic);
    const dir = try std.fmt.allocPrintSentinel(alloc, "{s}/texts-{x}-{x}-{d}", .{ root, hash.final(), @as(u64, @bitCast(clock.ticksMs())), one }, 0);
    errdefer alloc.free(dir);
    var names: std.ArrayList([*c]const u8) = .empty;
    var places: std.ArrayList([*c]const u8) = .empty;
    var sum: u64 = 0;
    for (list) |e| {
        if (!isText(at.entry, e.name)) continue;
        sum += e.size;
        if (sum > most_text) break;
        try names.append(a, (try a.dupeSentinel(u8, e.name, 0)).ptr);
        try places.append(a, (try std.fs.path.joinZ(a, &.{ dir, std.fs.path.basenamePosix(e.name) })).ptr);
    }
    if (names.items.len == 0) {
        alloc.free(dir);
        return null;
    }
    const io = std.Io.Threaded.global_single_threaded.io();
    try std.Io.Dir.cwd().createDirPath(io, dir);
    var n: u32 = 0;
    var err: cc.tile57_error = undefined;
    // What came out before a damaged entry counts.
    _ = cc.tile57_zip_extract(archive.ptr, names.items.ptr, places.items.ptr, names.items.len, null, null, &n, &err);
    return dir;
}

/// All texts and pictures of one folder have some megabytes.
const most_text = 64 << 20;
var made: std.atomic.Value(u32) = .init(0);

/// True for an entry that a chart in `folder` can name: no chart, no update, and with a
/// name that stays in the folder it is written to.
fn isText(folder: []const u8, name: []const u8) bool {
    if (!std.mem.eql(u8, std.fs.path.dirnamePosix(name) orelse "", folder)) return false;
    const base = std.fs.path.basenamePosix(name);
    if (base.len == 0 or base[0] == '.' or std.mem.indexOfAny(u8, base, "\\:") != null) return false;
    return !(isBase(base) or isUpdate(base) or isOwnChart(base));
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

test "the texts of a chart in a zip are the files beside it, and none leaves its folder" {
    const t = std.testing;
    try t.expect(isText("ENC_ROOT/US5MD1MC", "ENC_ROOT/US5MD1MC/US5MD1MC.TXT"));
    try t.expect(isText("", "NOTE.TXT"));
    for ([_][]const u8{ "ENC_ROOT/US5MD1MC/US5MD1MC.000", "ENC_ROOT/US5MD1MC/US5MD1MC.001", "ENC_ROOT/US5MD1MC/A.KAP", "ENC_ROOT/US4MD1PM/A.TXT", "ENC_ROOT/US5MD1MC/..", "ENC_ROOT/US5MD1MC/..\\A.TXT", "ENC_ROOT/US5MD1MC/C:A.TXT" }) |name|
        try t.expect(!isText("ENC_ROOT/US5MD1MC", name));
}
