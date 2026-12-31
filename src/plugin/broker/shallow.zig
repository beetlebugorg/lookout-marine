//! When there is too little water below the boat, and when there is enough again.
//!
//! A sounder knows it, and a mariner who looks at the chart does not. So the host raises
//! an alarm of its own. It sits in the core, so it works for each source of the depth.
//!
//! This part only decides. It reads no clock and no store: `Broker.watchDepth` gives it
//! both, and raises and ends the alarm.
//!
//! The depth is the one below the sounder, which sits somewhere between the waterline and
//! the keel. The boat counts from the waterline down, so the alarm comes early by the
//! depth of the sounder in the hull, and never late.

const std = @import("std");

/// So many readings one after the other are too shallow. A fish or a wake gives one.
pub const looks = 3;
/// The time from the first to the last of them, at the least.
pub const least_ms: i64 = 2_000;

/// The water is deep enough when it is deeper than the limit by this much, for so long.
/// Without both, waves at the limit would raise a new alarm each few seconds.
pub const margin = 0.2;
pub const clear_ms: i64 = 10_000;

/// The time between two readings counts as deep water up to this long
pub const most_gap_ms: i64 = 3_000;

/// A sounder that gives nothing for this long has lost the bottom, or it is off.
pub const gone_ms: i64 = 60_000;

/// An alarm that somebody answered goes after `alerts.alert_clear_ms` with nothing new, so
/// it is said again while the water is shallow.
pub const again_ms: i64 = 10_000;

/// The words have the depth in them, so a new reading is said too, but not more often.
pub const fresh_ms: i64 = 1_000;

/// With no depth for this long, the words say that the depth is an old one.
pub const old_ms: i64 = 10_000;

/// The deepest draft, and the most water below the keel, that a boat can have in meters
pub const most = 100;

/// What the boat needs, in meters.
pub const Boat = struct {
    draft: f64,
    /// The water that the person wants below the keel
    clearance: f64,
    /// The person set the draft. Else it is the one of a small boat, and the words say so.
    known: bool = true,

    fn limit(self: Boat, level: Level) f64 {
        return switch (level) {
            .enough => unreachable,
            .shallow => self.draft + self.clearance,
            .touch => self.draft,
        };
    }
};

pub const Level = enum {
    enough,
    /// Less than the draft and the water that must be left below the keel
    shallow,
    /// Less than the draft
    touch,
};

pub const Watch = struct {
    level: Level = .enough,
    /// Monotonic, when the level was said last
    said_ms: i64 = 0,
    /// The time stamp of the last reading, and when it came
    stamp: ?i64 = null,
    came_ms: i64 = 0,
    /// The last depth that was no 0, for the words
    depth: f64 = 0,
    depth_ms: i64 = 0,
    /// That depth is an old one: the sounder gives 0, or nothing.
    old: bool = false,
    /// The alarm ended as the sounder gives nothing any more, and not as the water is deep.
    lost: bool = false,
    /// The readings below the limit of each level, one after the other
    below: [2]Below = @splat(.{}),
    /// How long the water has been above the limit of the level of now
    deep_ms: ?i64 = null,

    const Below = struct { n: u32 = 0, since: i64 = 0 };

    /// One tick. `depth` is the last reading in meters, and `stamp` is its time, so that
    /// one reading does not count twice. It gives true when the level must be said: it is
    /// new, or it goes on.
    pub fn step(self: *Watch, boat: ?Boat, depth: ?f64, stamp: i64, mono_ms: i64) bool {
        const was = self.level;
        const b = boat orelse {
            self.* = .{};
            return was != .enough;
        };
        var new = false;
        if (depth) |d| if (self.stamp != stamp) {
            new = true;
            self.stamp = stamp;
            self.lost = false;
            self.came_ms = mono_ms;
            // Many sounders send 0 when they lose the bottom. A boat that comes to 0 m
            // had the alarm before, and keeps it.
            if (d > 0) {
                // Nobody knows how deep the water was between two readings, so a long
                // silence counts as a short one. A slow sounder still ends the alarm.
                const gap = @min(mono_ms - self.depth_ms, most_gap_ms);
                self.depth = d;
                self.depth_ms = mono_ms;
                self.look(b, d, mono_ms, gap);
            } else self.deep_ms = null;
        };
        self.old = mono_ms - self.depth_ms >= old_ms;
        if (self.stamp != null and mono_ms - self.came_ms >= gone_ms) self.* = .{ .depth = self.depth, .lost = was != .enough };
        if (self.level == was and (was == .enough or mono_ms - self.said_ms < @as(i64, if (new) fresh_ms else again_ms))) return false;
        self.said_ms = mono_ms;
        return true;
    }

    fn look(self: *Watch, b: Boat, d: f64, now: i64, gap: i64) void {
        for ([_]Level{ .shallow, .touch }, &self.below) |level, *run| {
            if (d >= b.limit(level)) {
                run.* = .{};
                continue;
            }
            if (run.n == 0) run.since = now;
            run.n += 1;
            if (@backingInt(level) <= @backingInt(self.level)) continue;
            if (run.n >= looks and now - run.since >= least_ms) {
                self.level = level;
                self.deep_ms = null;
            }
        }
        if (self.level == .enough) return;
        if (d < b.limit(self.level) + margin) {
            self.deep_ms = null;
            return;
        }
        const deep = if (self.deep_ms) |ms| ms + gap else 0;
        self.deep_ms = deep;
        if (deep < clear_ms) return;
        self.deep_ms = null;
        self.level = if (self.level == .touch and d < b.limit(.shallow) + margin) .shallow else .enough;
    }
};

// ---- tests ------------------------------------------------------------------

const t = std.testing;

/// Runs a watch as the broker does, ten times a second, for a boat that draws 1.7 m.
const Run = struct {
    w: Watch = .{},
    boat: ?Boat = .{ .draft = 1.7, .clearance = 0.6 },
    now: i64 = 0,
    said: usize = 0,

    /// `s` seconds with a new reading each `every` ms, or with none.
    fn go(self: *Run, depth: ?f64, s: i64, every: i64) void {
        var ms: i64 = 0;
        while (ms < s * 1000) : (ms += 100) {
            self.now += 100;
            const d: ?f64 = if (depth != null and every > 0) depth else null;
            const step = if (every > 0) @divFloor(self.now, every) else 0;
            if (self.w.step(self.boat, d, step, self.now)) self.said += 1;
        }
    }
};

test "shallow water sounds after three readings, and a single one does not" {
    var r: Run = .{};
    r.go(4.2, 60, 1000);
    r.go(1.5, 1, 1000);
    r.go(4.2, 60, 1000);
    try t.expectEqual(0, r.said);
    r.go(2.0, 5, 1000);
    try t.expectEqual(Level.shallow, r.w.level);
    const n = r.said;
    try t.expect(n > 0);
    // It is said again with each reading, and with none too.
    r.go(2.0, 10, 1000);
    try t.expectEqual(n + 10, r.said);
    r.go(null, 30, 0);
    try t.expectEqual(n + 13, r.said);
    // A fast sounder needs the same time.
    r = .{};
    r.go(2.0, 1, 200);
    try t.expectEqual(0, r.said);
    r.go(2.0, 2, 200);
    try t.expect(r.said > 0);
    // One that sends each eight seconds sounds too.
    r = .{};
    r.go(2.0, 30, 8000);
    try t.expectEqual(Level.shallow, r.w.level);
}

test "less water than the draft is a second alarm" {
    var r: Run = .{};
    r.go(2.0, 5, 1000);
    r.go(1.5, 5, 1000);
    try t.expectEqual(Level.touch, r.w.level);
    r.go(2.0, 20, 1000);
    try t.expectEqual(Level.shallow, r.w.level);
    r.go(5, 20, 1000);
    try t.expectEqual(Level.enough, r.w.level);
    // It can also come at once.
    r.go(1.5, 5, 1000);
    try t.expectEqual(Level.touch, r.w.level);
}

test "waves at the limit do not end the alarm" {
    var r: Run = .{};
    r.go(2.2, 5, 1000);
    for (0..20) |_| {
        r.go(2.8, 5, 1000);
        r.go(2.2, 2, 1000);
        try t.expectEqual(Level.shallow, r.w.level);
    }
    // Just above the limit is not enough water.
    r.go(2.4, 60, 1000);
    try t.expectEqual(Level.shallow, r.w.level);
    r.go(2.8, 15, 1000);
    try t.expectEqual(Level.enough, r.w.level);
}

test "a slow sounder ends the alarm too" {
    for ([_]i64{ 1, 9, 10, 12, 20, 30, 50 }) |every| {
        var r: Run = .{};
        r.go(1.9, 5 * every, every * 1000);
        try t.expectEqual(Level.shallow, r.w.level);
        r.go(5, 2 * every, every * 1000);
        try t.expectEqual(Level.shallow, r.w.level);
        r.go(5, @max(15, 4 * every), every * 1000);
        try t.expectEqual(Level.enough, r.w.level);
        try t.expect(!r.w.lost);
    }
}

test "a sounder that loses the bottom raises nothing, and ends nothing at once" {
    var r: Run = .{};
    r.go(40, 20, 1000);
    r.go(0, 300, 1000);
    try t.expectEqual(0, r.said);
    r.go(1.9, 5, 1000);
    r.go(null, 50, 0);
    try t.expectEqual(Level.shallow, r.w.level);
    r.go(null, 20, 0);
    try t.expectEqual(Level.enough, r.w.level);
    r.go(null, 300, 0);
    try t.expectEqual(Level.enough, r.w.level);
    // A boat that is aground can have a sounder that gives only 0. The alarm stays, and
    // its depth is an old one.
    r.go(1.9, 5, 1000);
    try t.expect(!r.w.old);
    r.go(0, 300, 1000);
    try t.expectEqual(Level.shallow, r.w.level);
    try t.expect(r.w.old);
    r.go(1.9, 1, 1000);
    try t.expect(!r.w.old);
    // From Iris: one deep reading, no bottom, and one deep reading are no deep water.
    r.go(5, 1, 1000);
    r.go(0, 15, 1000);
    r.go(5, 1, 1000);
    try t.expectEqual(Level.shallow, r.w.level);
    r.go(5, 15, 1000);
    try t.expectEqual(Level.enough, r.w.level);
    try t.expect(!r.w.lost);
    // The same with nothing at all between the two, as from a loose plug.
    for ([_]i64{ 12, 15, 40, 58 }) |silent| {
        r.go(1.9, 5, 1000);
        r.go(5, 1, 1000);
        r.go(null, silent, 0);
        r.go(5, 1, 1000);
        try t.expectEqual(Level.shallow, r.w.level);
        r.go(5, 15, 1000);
        try t.expectEqual(Level.enough, r.w.level);
        try t.expect(!r.w.lost);
    }
    // A few deep readings, a silence, and one more are not enough.
    r.go(1.9, 5, 1000);
    r.go(5, 3, 1000);
    r.go(null, 9, 0);
    r.go(5, 1, 1000);
    try t.expectEqual(Level.shallow, r.w.level);
    r.go(5, 15, 1000);
    try t.expectEqual(Level.enough, r.w.level);
    // Somebody pulls the plug.
    r.go(1.9, 5, 1000);
    r.go(null, 70, 0);
    try t.expectEqual(Level.enough, r.w.level);
    try t.expect(r.w.lost);
}

test "with no boat there is no alarm" {
    var r: Run = .{ .boat = null };
    r.go(0.5, 60, 1000);
    try t.expectEqual(0, r.said);
    r.boat = .{ .draft = 1.7, .clearance = 0.6 };
    r.go(0.5, 5, 1000);
    try t.expectEqual(Level.touch, r.w.level);
    r.boat = null;
    r.go(0.5, 5, 1000);
    try t.expectEqual(Level.enough, r.w.level);
}
