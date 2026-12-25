//! The size of the stack of a thread, with room for the thread-local data.
//!
//! On Linux with glibc the thread-local data of the program lies on the stack
//! of each thread. The core is a library, so a program can have more of it than
//! a small stack holds. Then no such thread starts, and a plugin gets no data:
//! the ztk app has 560 KB.

const std = @import("std");
const builtin = @import("builtin");

/// `bytes` for the code of the thread, and the thread-local data beside it.
pub fn size(bytes: usize) usize {
    return bytes + threadLocalBytes();
}

/// 0 is "not read yet". Two threads that read it at once find the same number.
var cached: std.atomic.Value(usize) = .init(0);

fn threadLocalBytes() usize {
    if (builtin.os.tag != .linux) return 0;
    const known = cached.load(.monotonic);
    if (known != 0) return known;
    // The C library has data of its own there.
    var sum: usize = 64 * 1024;
    std.posix.dl_iterate_phdr(&sum, error{Stop}, add) catch {};
    cached.store(sum, .monotonic);
    return sum;
}

fn add(info: *std.posix.dl_phdr_info, _: usize, sum: *usize) error{Stop}!void {
    for (info.phdr[0..info.phnum]) |*h| {
        if (h.type == .TLS) sum.* += @intCast(h.memsz + h.@"align");
    }
}

// ---- tests ---------------------------------------------------------------------

test "a thread with a small stack starts in a program with much thread-local data" {
    const Big = struct {
        threadlocal var data: [600 * 1024]u8 = @splat(0);
        fn run(got: *u8) void {
            // Without this an optimized build drops the data, and the test only
            // covers the smaller data of the test runner.
            std.mem.doNotOptimizeAway(&data);
            data[data.len - 1] = 7;
            got.* = data[data.len - 1];
        }
    };
    if (builtin.os.tag == .linux) try std.testing.expect(threadLocalBytes() > 600 * 1024);
    var got: u8 = 0;
    const th = try std.Thread.spawn(.{ .stack_size = size(256 * 1024) }, Big.run, .{&got});
    th.join();
    try std.testing.expectEqual(7, got);
}
