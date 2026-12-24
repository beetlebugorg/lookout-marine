//! Files and folders of the system, on each system of the app.
//!
//! The `std.Io` that ztk has on iOS opens and reads files, and every other
//! function of it fails. So these use libc there.

const std = @import("std");
const ios = @import("builtin").os.tag == .ios;

/// True when `path` is there.
pub fn exists(io: std.Io, path: [:0]const u8) bool {
    if (ios) return std.c.access(path, std.c.F_OK) == 0;
    std.Io.Dir.cwd().access(io, path, .{}) catch return false;
    return true;
}

/// Makes the folder `path`, which is absolute, and each folder above it.
pub fn makeFolder(io: std.Io, path: []const u8) !void {
    if (ios) return makeEach(path);
    try std.Io.Dir.cwd().createDirPath(io, path);
}

/// Gives `from` the name `to`, in one step.
pub fn rename(io: std.Io, from: [:0]const u8, to: [:0]const u8) !void {
    if (ios) return if (std.c.rename(from, to) == 0) {} else error.Rename;
    const here = std.Io.Dir.cwd();
    try here.rename(from, here, to, io);
}

fn makeEach(path: []const u8) !void {
    var buf: [std.c.PATH_MAX]u8 = undefined;
    if (path.len >= buf.len) return error.NameTooLong;
    @memcpy(buf[0..path.len], path);
    buf[path.len] = 0;
    // The end of each part. A folder above that is there already gives an
    // error too, so only the last answer counts.
    for (1..path.len + 1) |i| {
        if (i < path.len and path[i] != '/') continue;
        buf[i] = 0;
        const made = std.c.mkdir(buf[0..i :0], 0o755) == 0 or std.c.errno(@as(c_int, -1)) == .EXIST;
        if (i == path.len) return if (made) {} else error.Folder;
        buf[i] = '/';
    }
}

test "makeEach makes each folder, and again with no error" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const top = try tmp.dir.realPathFileAlloc(t.io, ".", t.allocator);
    defer t.allocator.free(top);
    const path = try std.fs.path.joinZ(t.allocator, &.{ top, "a", "b", "c" });
    defer t.allocator.free(path);
    try makeEach(path);
    try makeEach(path);
    try t.expect(exists(t.io, path));
    // A file in the way.
    try tmp.dir.writeFile(t.io, .{ .sub_path = "file", .data = "x" });
    const bad = try std.fs.path.joinZ(t.allocator, &.{ top, "file", "below" });
    defer t.allocator.free(bad);
    try t.expectError(error.Folder, makeEach(bad));
}
