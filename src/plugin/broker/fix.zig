//! When the position of the boat is lost, and when it is back.
//!
//! With no position the AIS plugin finds no ship that comes too close, and says
//! nothing. A mariner who hears nothing believes that nothing is near. So the
//! host raises one alarm of its own. It sits in the core and not in a shell, so
//! it also rings when the bar is hidden.
//!
//! This part only decides. It reads no clock and no store: `Broker.watchFix`
//! gives it both, and raises and ends the alarm.

const std = @import("std");

const vstore = @import("../store.zig");
const SourceId = vstore.SourceId;

/// A position that is away for this long is lost. A shorter gap is a tunnel, a
/// bridge or a bad cable, and the bar of the shell shows it.
pub const lost_ms: i64 = 30_000;

/// The position is back when it has come for this long with no new loss.
/// Without this a bad cable would raise a new alarm at each gap.
pub const back_ms: i64 = 30_000;

/// After a person changed the source, a position counts only after this time. A
/// connection that is switched off can still send for a moment.
pub const settle_ms: i64 = 10_000;

/// The tick of the broker runs ten times a second. A step this long says that the
/// computer slept.
pub const slept_ms: i64 = 5_000;

/// An alarm that somebody answered goes after `alerts.alert_clear_ms` with
/// nothing new, so it is said again while the position is away.
pub const again_ms: i64 = 10_000;

pub const Say = enum {
    nothing,
    /// The position is lost. Said again while it is.
    lost,
    /// It is back, so the alarm is over.
    back,
};

pub const Watch = struct {
    /// A position came, so there is one to lose. Without this Lookout would
    /// sound for each person who has no instruments.
    had: bool = false,
    /// The source of the last position.
    source: SourceId = 0,
    /// Monotonic, when a position was there last.
    seen_ms: i64 = 0,
    /// Monotonic, when it came back after a loss, or null while it is away.
    back_since: ?i64 = null,
    /// The alarm is up.
    up: bool = false,
    said_ms: i64 = 0,
    /// Monotonic, from when on a position counts. See `settle_ms`.
    from_ms: ?i64 = null,
    mono_ms: ?i64 = null,
    steady_ms: i64 = 0,

    /// One tick. `source` is who gives the position now, or null when nobody
    /// gives one that is fresh.
    ///
    /// `steady_ms` runs on while the computer sleeps, and the monotonic clock of Linux
    /// stands still in it. The clock of the wall is not here: a Pi with no clock of its
    /// own sets it when the network comes, and that must not put off the alarm.
    pub fn step(self: *Watch, source: ?SourceId, mono_ms: i64, steady_ms: i64) Say {
        const slept = if (self.mono_ms) |last|
            mono_ms - last > slept_ms or steady_ms - self.steady_ms > slept_ms
        else
            false;
        self.mono_ms = mono_ms;
        self.steady_ms = steady_ms;
        if (slept) {
            // The instruments get the full time again to come back. An alarm that
            // is up stays, so it still ends when they do.
            self.seen_ms = mono_ms;
            self.back_since = null;
        }

        if (source) |s| {
            if (self.from_ms) |from| {
                if (mono_ms < from) return .nothing;
                self.from_ms = null;
            }
            self.had = true;
            self.source = s;
            self.seen_ms = mono_ms;
            if (!self.up) return .nothing;
            const since = self.back_since orelse {
                self.back_since = mono_ms;
                return .nothing;
            };
            if (mono_ms - since < back_ms) return .nothing;
            self.up = false;
            self.back_since = null;
            return .back;
        }

        if (!self.had or mono_ms - self.seen_ms < lost_ms) return .nothing;
        self.back_since = null;
        if (self.up and mono_ms - self.said_ms < again_ms) return .nothing;
        self.up = true;
        self.said_ms = mono_ms;
        return .lost;
    }

    /// A person switched off or changed what gave the position, or the alarm
    /// about its plugin says it already. True when the alarm was up.
    pub fn forget(self: *Watch, base: SourceId, span: u32, mono_ms: i64) bool {
        if (!self.had or self.source < base or self.source - base >= span) return false;
        const was = self.up;
        self.had = false;
        self.up = false;
        self.back_since = null;
        self.from_ms = mono_ms + settle_ms;
        return was;
    }
};

// ---- tests ------------------------------------------------------------------

const t = std.testing;

/// The steady clock of the tests, far from the monotonic one.
const steady0: i64 = 1_700_000_000_000;

/// Runs a watch as the broker does, ten times a second.
const Run = struct {
    w: Watch = .{},
    now: i64 = 0,
    steady: i64 = steady0,
    lost: usize = 0,
    back: usize = 0,
    was_up: bool = false,

    /// `s` seconds with a position from `source`, or with none.
    fn go(self: *Run, source: ?SourceId, s: i64) void {
        var left = s * 10;
        while (left > 0) : (left -= 1) {
            self.now += 100;
            self.steady += 100;
            switch (self.w.step(source, self.now, self.steady)) {
                .nothing => {},
                // Said again is no new alarm.
                .lost => if (!self.was_up) {
                    self.lost += 1;
                },
                .back => self.back += 1,
            }
            self.was_up = self.w.up;
        }
    }
};

test "a position that is away for 30 seconds is lost, one time" {
    var r: Run = .{};
    r.go(7, 60);
    r.go(null, 29);
    try t.expectEqual(@as(usize, 0), r.lost);
    r.go(null, 600);
    try t.expectEqual(@as(usize, 1), r.lost);
    r.go(7, 29);
    try t.expectEqual(@as(usize, 0), r.back);
    r.go(7, 2);
    try t.expectEqual(@as(usize, 1), r.back);
    // The next loss is a new one.
    r.go(null, 40);
    try t.expectEqual(@as(usize, 2), r.lost);
}

test "a boat that never had a position has none to lose" {
    var r: Run = .{};
    r.go(null, 3600);
    try t.expectEqual(@as(usize, 0), r.lost);
}

test "another source that gives the position keeps it quiet" {
    var r: Run = .{};
    r.go(7, 60);
    r.go(null, 6);
    r.go(8, 600);
    try t.expectEqual(@as(usize, 0), r.lost);
    r.go(null, 31);
    try t.expectEqual(@as(usize, 1), r.lost);
}

test "short gaps are no loss, and a cable that comes and goes is one alarm" {
    var r: Run = .{};
    for (0..20) |_| {
        r.go(7, 5);
        r.go(null, 8);
    }
    try t.expectEqual(@as(usize, 0), r.lost);
    for (0..20) |_| {
        r.go(null, 40);
        r.go(7, 5);
    }
    try t.expectEqual(@as(usize, 1), r.lost);
    try t.expectEqual(@as(usize, 0), r.back);
}

test "a person who switches the source off hears nothing" {
    var r: Run = .{};
    r.go(7, 60);
    try t.expect(!r.w.forget(5, 3, r.now));
    // The connection still sends for a moment.
    r.go(7, 2);
    r.go(null, 600);
    try t.expectEqual(@as(usize, 0), r.lost);
    // Switched on again, it is watched again.
    r.go(7, 20);
    r.go(null, 31);
    try t.expectEqual(@as(usize, 1), r.lost);
    try t.expect(r.w.forget(5, 3, r.now));
}

test "a change of another plugin does not stop the watch" {
    var r: Run = .{};
    r.go(7, 60);
    try t.expect(!r.w.forget(8, 4, r.now));
    try t.expect(!r.w.forget(1, 6, r.now));
    r.go(null, 31);
    try t.expectEqual(@as(usize, 1), r.lost);
}

test "an alarm that is up in a sleep ends when the position is back" {
    var r: Run = .{};
    r.go(7, 60);
    r.go(null, 40);
    r.steady += 8 * 3_600_000;
    r.go(null, 5);
    try t.expect(r.w.up);
    r.go(7, 31);
    try t.expectEqual(@as(usize, 1), r.lost);
    try t.expectEqual(@as(usize, 1), r.back);
}

test "a computer that slept gives the instruments 30 seconds" {
    // One clock at a time: the monotonic one stands still in a sleep on Linux.
    for ([_]bool{ true, false }) |mono_too| {
        var r: Run = .{};
        r.go(7, 60);
        r.go(null, 20);
        r.steady += 8 * 3_600_000;
        if (mono_too) r.now += 8 * 3_600_000;
        r.go(null, 29);
        try t.expectEqual(@as(usize, 0), r.lost);
        r.go(null, 2);
        try t.expectEqual(@as(usize, 1), r.lost);
    }
}
