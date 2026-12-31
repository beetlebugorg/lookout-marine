//! What a shell reads about the alerts: the C structs that include/lookout-plugins.h
//! declares, and the records behind them. A public struct is the first field of its
//! record, so the pointer a shell holds is the record's own address.

const std = @import("std");
const owned = @import("owned");

pub const str = owned.str;
pub const strs = owned.strs;
pub const published = owned.published;
pub const fill = owned.fill;

// ---- what the plugins are alarming about --------------------------------------

/// An alarm is audible and repeats until it is acknowledged. A warning and a
/// notice are visible only. A marine alarm does not time out, and looking at it
/// is not acknowledging it.
pub const Severity = enum(c_int) { notice = 0, warning = 1, alarm = 2 };

pub const Alert = extern struct {
    /// What an acknowledgement names. Never reused.
    id: u64,
    plugin: [*:0]const u8,
    title: [*:0]const u8,
    body: [*:0]const u8,
    severity: Severity,
    acknowledged: c_int,
    /// Wall clock in milliseconds since the epoch.
    raised: i64,
    ended: i64,
};

pub const AlertRec = extern struct { alert: Alert };

/// The alerts a shell holds until it frees them.
pub const Alerts = owned.Owned(Alert);

const t = std.testing;

test "the values and the record are the ones the header states" {
    try t.expectEqual(@as(c_int, 2), @backingInt(Severity.alarm));
    try t.expectEqual(@as(usize, 0), @offsetOf(AlertRec, "alert"));
}
