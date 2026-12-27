//! How much room a device has left for files.

const std = @import("std");
const builtin = @import("builtin");

/// The bytes that this user can still write at `path`, or null when the system
/// does not say. The folder must exist.
pub fn free(path: []const u8) ?u64 {
    var buf: [4096]u8 = undefined;
    const p = std.fmt.bufPrintSentinel(&buf, "{s}", .{path}, 0) catch return null;
    switch (builtin.os.tag) {
        .windows => {
            var wide: [4096]u16 = undefined;
            const n = std.unicode.wtf8ToWtf16Le(wide[0 .. wide.len - 1], path) catch return null;
            wide[n] = 0;
            var room: u64 = 0;
            return if (GetDiskFreeSpaceExW(wide[0..n :0], &room, null, null) == 0) null else room;
        },
        .linux, .macos, .ios => {
            // The fields have other sizes on a system of 32 bits.
            if (@sizeOf(usize) != 8) return null;
            var s: Statvfs = .{};
            if (statvfs(p, &s) != 0) return null;
            return std.math.mul(u64, s.unit, s.for_user) catch null;
        },
        else => return null,
    }
}

const Count = if (builtin.os.tag.isDarwin()) c_uint else u64;

/// The start of the C `struct statvfs`. `rest` is longer than what any of the
/// systems has after it.
const Statvfs = extern struct {
    block: c_ulong = 0,
    /// The size that the counts below are in.
    unit: c_ulong = 0,
    blocks: Count = 0,
    free: Count = 0,
    /// Without the part that only the system may fill.
    for_user: Count = 0,
    rest: [16]u64 = @splat(0),
};
extern "c" fn statvfs(path: [*:0]const u8, out: *Statvfs) c_int;
extern "kernel32" fn GetDiskFreeSpaceExW(path: [*:0]const u16, for_user: ?*u64, total: ?*u64, all_free: ?*u64) callconv(.winapi) c_int;

test "a folder has room, and one that is not there says nothing" {
    if (@sizeOf(usize) != 8) return error.SkipZigTest;
    const room = free(".").?;
    // More than nothing, and less than any disk
    try std.testing.expect(room > 0 and room < 1 << 60);
    try std.testing.expectEqual(null, free("a folder that is not here"));
}
