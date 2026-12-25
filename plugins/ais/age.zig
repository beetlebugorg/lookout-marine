//! How long the report of a target counts, and when its symbol says that it is old.
//!
//! THE AGE DECIDES AND NOTHING ELSE. A receiver without power, a lost network, and
//! a ship behind an island look the same here, and to the mariner as well: nobody
//! heard this ship since then.
//!
//! WHERE THE NUMBERS COME FROM. ITU-R M.1371 says how often a station transmits. A
//! ship under way sends each 2 to 10 s (class A) or each 5 to 30 s (class B). A ship
//! that lies still, and an aid to navigation, send each 3 minutes. So one limit for
//! all is wrong: at 3 minutes a ship at anchor goes off the chart between two of its
//! reports. The old look begins when two reports are missing at the slowest rate of
//! the kind. The standards for radar and ECDIS (IEC 62388) have a table of their own,
//! which this project does not have.

const std = @import("std");

pub const Limits = struct {
    /// Older than this, the target has the symbol of an old one, with no lines.
    old_ms: i64,
    /// Older than this, it leaves the chart and the list.
    gone_ms: i64,
};

/// At this speed or less, a ship can send each 3 minutes. 2 knots, the limit of
/// class B. Class A has 3 knots and an anchor, which the store does not know.
pub const slow_mps: f64 = 2.0 * 1852.0 / 3600.0;

const under_way = Limits{ .old_ms = 60_000, .gone_ms = 180_000 };
/// The host drops a ship at ten minutes as well.
const each_three_minutes = Limits{ .old_ms = 360_000, .gone_ms = 600_000 };

/// A beacon of distress sends each minute. It can drift faster than 2 knots, and the
/// last place of a person in the water is the most important one on the chart. So it
/// stays for as long as the host has it.
pub const of_distress = Limits{ .old_ms = 120_000, .gone_ms = 600_000 };

/// The limits of one target. A ship that never sent its speed can be under way, so
/// it gets the old look early, and it stays as long as one that lies still.
pub fn limits(aton: bool, sog_mps: ?f64) Limits {
    if (aton) return each_three_minutes;
    const sog = sog_mps orelse return .{ .old_ms = under_way.old_ms, .gone_ms = each_three_minutes.gone_ms };
    return if (sog <= slow_mps) each_three_minutes else under_way;
}

/// After this time with no report at all, the mariner must know it.
pub const quiet_ms: i64 = 180_000;

/// The minutes of silence that the chart must say, or null when it says nothing.
///
/// `since_ms` is the time since the last report of any target, null when nobody
/// was heard yet: a boat that never heard a ship has no receiver, or an empty sea,
/// and no line. `all_old` is true when each target that is left looks old by its
/// own limit, and when none is left. A ship at anchor sends each 3 minutes, so
/// with one in the list, 3 minutes of silence are only the time between two of
/// its reports.
pub fn quiet(since_ms: ?i64, all_old: bool) ?i64 {
    const since = since_ms orelse return null;
    if (since < quiet_ms or !all_old) return null;
    return @divFloor(since, 60_000);
}

const t = std.testing;

test "silence is said after 3 minutes, with the true minutes" {
    try t.expectEqual(@as(?i64, null), quiet(quiet_ms - 1, true));
    try t.expectEqual(@as(?i64, 3), quiet(quiet_ms, true));
    try t.expectEqual(@as(?i64, 7), quiet(7 * 60_000 + 59_000, true));
}

test "a boat that never heard a ship has no line about silence" {
    try t.expectEqual(@as(?i64, null), quiet(null, true));
}

test "a ship at anchor that is between two of its reports is no silence" {
    try t.expectEqual(@as(?i64, null), quiet(200_000, false));
    try t.expectEqual(@as(?i64, 6), quiet(each_three_minutes.old_ms + 1, true));
}

test "a ship under way is old after a minute and gone after three" {
    try t.expectEqual(under_way, limits(false, 5.0));
    try t.expectEqual(under_way, limits(false, slow_mps + 0.01));
}

test "a ship at anchor and an aid stay between two of their reports" {
    const between_ms = 180_000;
    for ([_]Limits{ limits(false, 0), limits(false, slow_mps), limits(true, null), limits(true, 5) }) |l| {
        try t.expect(l.old_ms > between_ms);
        try t.expect(l.gone_ms > l.old_ms);
    }
}

test "a ship of unknown speed looks old early and goes late" {
    const l = limits(false, null);
    try t.expectEqual(under_way.old_ms, l.old_ms);
    try t.expectEqual(each_three_minutes.gone_ms, l.gone_ms);
}
