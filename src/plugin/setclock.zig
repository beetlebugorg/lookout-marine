//! When somebody sets the clock of the computer.
//!
//! The stores hold the time of each value on that clock, as a value can be old when
//! it comes: a Signal K server sends the last place that it knows. So a clock that is
//! set changes the age of each value. Set back, it makes a place of a silent GPS new
//! again, and set forward, it takes each ship from the chart.
//!
//! So the times in the stores move with the clock, and each age stays as it was. A
//! second clock that nobody can set, and that also runs while the computer sleeps,
//! says by how much.

const std = @import("std");

/// The two clocks are read one after the other. A smaller step can be the time
/// between, and a clock that a server corrects in small steps comes here in the end.
pub const step_ms: i64 = 200;

pub const SetClock = struct {
    /// The clock of the wall less the steady one, as the stores have it.
    apart_ms: ?i64 = null,

    /// By how much somebody set the clock since the last look, or 0.
    pub fn look(self: *SetClock, wall_ms: i64, steady_ms: i64) i64 {
        const apart = wall_ms - steady_ms;
        const was = self.apart_ms orelse apart;
        self.apart_ms = was;
        const by = apart - was;
        if (@abs(by) < step_ms) return 0;
        self.apart_ms = apart;
        return by;
    }
};

/// The time `ts_ms` on the clock that somebody set `by_ms` further. A value that came
/// after the last look can have the new time already, so the nearer one to now counts.
pub fn moved(ts_ms: i64, by_ms: i64, now_ms: i64, just_came: bool) i64 {
    if (just_came and @abs(now_ms - ts_ms) <= @abs(now_ms - ts_ms - by_ms)) return ts_ms;
    return ts_ms + by_ms;
}

const t = std.testing;

test "a clock that somebody sets is seen one time, and its drift in the end" {
    var c: SetClock = .{};
    try t.expectEqual(@as(i64, 0), c.look(1_000_000, 500));
    try t.expectEqual(@as(i64, 0), c.look(1_000_150, 600));
    try t.expectEqual(@as(i64, -15_000), c.look(985_700, 1_200));
    try t.expectEqual(@as(i64, 0), c.look(985_800, 1_300));
    // Both run on while the computer sleeps.
    try t.expectEqual(@as(i64, 0), c.look(985_800 + 3_600_000, 1_300 + 3_600_000));
    var by: i64 = 0;
    var i: i64 = 0;
    while (i < 1000) : (i += 1) by += c.look(4_585_800 + i * 101, 3_601_300 + i * 100);
    try t.expect(by >= 800 and by <= 1000);
}

test "a value that came with the new time stays" {
    try t.expectEqual(@as(i64, 85_000), moved(100_000, -15_000, 94_000, false));
    try t.expectEqual(@as(i64, 93_950), moved(93_950, -15_000, 94_000, true));
    try t.expectEqual(@as(i64, 93_950), moved(108_950, -15_000, 94_000, true));
    try t.expectEqual(@as(i64, 199_950), moved(199_950, 100_000, 200_000, true));
    try t.expectEqual(@as(i64, 199_950), moved(99_950, 100_000, 200_000, true));
}
