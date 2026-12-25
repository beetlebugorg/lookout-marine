//! Puts the calling thread behind the window: the work on it still takes
//! each core that is free, and the picture and the hand go first. On Linux
//! the threads that it starts inherit this. On macOS and Windows they do
//! not, and tile57 hands the rank on to its workers (`src/rank.zig` there).
//!
//! On Linux the low rank is not enough: on a Raspberry Pi 5 the chart under a
//! finger lost a third to a half of its speed to four busy cores. So half of
//! the workers wait while a hand moves the chart, and `quiet_ms` longer. A
//! worker waits between two charts, in `giveWay`.

const std = @import("std");
const builtin = @import("builtin");
const clock = @import("clock.zig");
const sleepMs = @import("lock.zig").sleepMs;

const waits = builtin.os.tag == .linux;
/// How long the workers wait after the last move.
const quiet_ms: i64 = 3000;
/// When a hand last moved the chart, in `clock.ticksMs`. 0 is never.
var moved: std.atomic.Value(i64) = .init(0);

/// A hand moved the chart now.
pub fn handMoved() void {
    if (comptime waits) moved.store(clock.ticksMs(), .monotonic);
}

/// True when one more worker waits: `resting` of `workers` wait already.
fn rests(now: i64, last: i64, resting: u32, workers: u32) bool {
    return last != 0 and now - last < quiet_ms and resting < workers / 2;
}

/// Keeps the calling worker here while a hand moves the chart, when fewer than
/// half of `workers` wait. `resting` counts them. A `stop` ends the wait.
pub fn giveWay(resting: *std.atomic.Value(u32), workers: u32, stop: *const std.atomic.Value(bool)) void {
    if (comptime !waits) return;
    const before = resting.fetchAdd(1, .acq_rel);
    defer _ = resting.fetchSub(1, .acq_rel);
    while (rests(clock.ticksMs(), moved.load(.monotonic), before, workers) and !stop.load(.acquire)) sleepMs(50);
}

test "half of the workers wait while a hand moves the chart, and some seconds longer" {
    const t = std.testing;
    try t.expect(!rests(10_000, 0, 0, 4));
    try t.expect(rests(10_000, 9_990, 0, 4));
    try t.expect(rests(10_000, 9_990, 1, 4));
    try t.expect(!rests(10_000, 9_990, 2, 4));
    try t.expect(rests(12_900, 10_000, 0, 4));
    try t.expect(!rests(13_000, 10_000, 0, 4));
    // The one worker of a small board never waits, and one of three does.
    try t.expect(!rests(10_000, 9_990, 0, 1));
    try t.expect(rests(10_000, 9_990, 0, 3));
    try t.expect(!rests(10_000, 9_990, 1, 3));
}

const c = struct {
    extern "c" fn setpriority(which: c_int, who: c_uint, prio: c_int) c_int;
    extern "c" fn pthread_set_qos_class_self_np(class: c_uint, relative: c_int) c_int;
    extern "kernel32" fn GetCurrentThread() callconv(.winapi) *anyopaque;
    extern "kernel32" fn SetThreadPriority(thread: *anyopaque, priority: c_int) callconv(.winapi) c_int;
};

pub fn enter() void {
    const tag = builtin.os.tag;
    // The number 0 is this thread alone.
    if (comptime tag == .linux) _ = c.setpriority(0, 0, 10);
    // The last place in QOS_CLASS_DEFAULT. QOS_CLASS_UTILITY goes to the slow
    // cores: on an M1 it prepared a quarter of the charts in the same time, and
    // the window was no quicker for it.
    if (comptime tag.isDarwin()) _ = c.pthread_set_qos_class_self_np(0x15, -15);
    // THREAD_PRIORITY_BELOW_NORMAL
    if (comptime tag == .windows) _ = c.SetThreadPriority(c.GetCurrentThread(), -1);
}
