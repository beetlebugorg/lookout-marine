//! The heap of glibc, which the core and the driver of the graphics take their
//! memory from on Linux.
//!
//! glibc takes a large block straight from the system and gives it back when it
//! is freed. But with each such free it raises the size of "large", up to 32 MB.
//! The core frees blocks of that size at the start, for the sheet of the signs.
//! After that no block is large, and each thread keeps what its tiles had: 110 MB
//! of 390 MB for one harbor. A size that somebody set stays as it is.

const builtin = @import("builtin");
const std = @import("std");

const glibc = builtin.os.tag == .linux and builtin.abi.isGnu();
const large = 128 << 10;

extern "c" fn mallopt(what: c_int, value: c_int) c_int;
const M_MMAP_THRESHOLD = -3;

/// Before the first large block is freed.
pub fn giveBack() void {
    if (glibc) _ = mallopt(M_MMAP_THRESHOLD, large);
}

test "a large block goes back to the system, also after a larger one was freed" {
    if (!glibc) return error.SkipZigTest;
    const Info = extern struct { arena: usize, ordblks: usize, smblks: usize, hblks: usize, hblkhd: usize, usmblks: usize, fsmblks: usize, uordblks: usize, fordblks: usize, keepcost: usize };
    const mallinfo2 = @extern(*const fn () callconv(.c) Info, .{ .name = "mallinfo2" });
    giveBack();
    // The compiler leaves out a block that nobody looks at.
    const larger = std.c.malloc(20 << 20);
    std.mem.doNotOptimizeAway(larger);
    std.c.free(larger);
    const before = mallinfo2().hblkhd;
    const block = std.c.malloc(1 << 20);
    std.mem.doNotOptimizeAway(block);
    try std.testing.expect(mallinfo2().hblkhd >= before + (1 << 20));
    std.c.free(block);
    try std.testing.expectEqual(before, mallinfo2().hblkhd);
}
