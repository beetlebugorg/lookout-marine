//! Write a file whole or not at all: put the bytes under a temporary name
//! beside the target, flush them to the disk, then rename over the target.
//!
//! The flush before the rename is the point. A rename can reach the disk
//! ahead of the data it names, so a power loss between the two could leave
//! the real name pointing at an empty or a half file. The flush orders the
//! data ahead of the name. On any error the temporary file is removed, so a
//! failed write leaves neither a stray temporary nor a half file behind, and
//! never an empty file over the one that was already there.

const std = @import("std");

/// Write `bytes` under `tmp`, flush them, then rename `tmp` over `path`.
pub fn writeSyncRename(io: std.Io, tmp: []const u8, path: []const u8, bytes: []const u8) !void {
    const cwd = std.Io.Dir.cwd();
    try cwd.writeFile(io, .{ .sub_path = tmp, .data = bytes });
    errdefer cwd.deleteFile(io, tmp) catch {};
    var f = try cwd.openFile(io, tmp, .{ .mode = .read_write });
    f.sync(io) catch |e| {
        f.close(io);
        return e;
    };
    f.close(io);
    try cwd.rename(tmp, cwd, path, io);
}

var aside_serial: std.atomic.Value(u32) = .init(0);

/// A fresh name for a damaged copy of `path`: `<path>.broken-<ms>-<n>`, the time
/// and a count for this process, so repeated damage never writes over an
/// earlier copy. The caller frees it.
pub fn asideName(gpa: std.mem.Allocator, path: []const u8, now_ms: i64) ![:0]u8 {
    const n = aside_serial.fetchAdd(1, .monotonic);
    return std.fmt.allocPrintSentinel(gpa, "{s}.broken-{d}-{d}", .{ path, now_ms, n }, 0);
}
