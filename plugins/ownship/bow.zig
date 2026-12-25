//! Which way the hull points when no compass says it.
//!
//! The course over ground is where the boat goes and not where its bow points.
//! Under way the two are close enough. At anchor the course is the noise of the
//! GPS, from every direction, and a hull that follows it spins.
//!
//! Pure state, no host imports: `zig build test` runs the tests natively.

const std = @import("std");

const knot_mps: f64 = 1852.0 / 3600.0;

/// The hull follows the course from this speed on.
///
/// Measured with made-up noise, one fix each second for twenty days, a Gauss
/// error on each axis of the speed. A GPS at rest that says 0.2 knots on
/// average never gets here. One that says 0.3 knots gets here 31 times in a
/// day, and 0.7 knots 2170 times. At one knot of true speed the noise turns the
/// course by 9 and by 14 degrees (rms), and that is as good as it gets with no
/// compass.
pub const follow_mps: f64 = 1.0 * knot_mps;

/// And it stops to follow below this speed. The gap keeps a boat that makes just
/// one knot from switching to and fro: 25 times an hour in place of 456.
pub const release_mps: f64 = 0.7 * knot_mps;

/// RMC has one decimal of a knot, so one knot arrives a hair under or over it.
const rounding_mps: f64 = 0.01 * knot_mps;

pub const Bow = struct {
    following: bool = false,
    /// The boat makes way, or nothing says its speed. The heading line needs it:
    /// at anchor a line from the bow reads as if the boat went there. The speeds
    /// are the ones of `follow_mps`, as the question is the same: is it more than
    /// the noise of the GPS?
    under_way: bool = true,
    /// The last direction that was known. The hull keeps it, because the symbol
    /// needs some angle and north would be a guess as well. The heading line is
    /// what says that the direction is live, and it goes.
    hull_deg: f64 = 0,

    /// The direction of the bow, or null when nobody knows it. A course with no
    /// speed beside it can be noise, so it does not count.
    pub fn update(self: *Bow, compass: ?f64, course: ?f64, speed_mps: ?f64) ?f64 {
        const way = if (self.under_way) release_mps else follow_mps;
        self.under_way = if (speed_mps) |v| v >= way - rounding_mps else true;
        const limit = if (self.following) release_mps else follow_mps;
        self.following = course != null and (speed_mps orelse 0) >= limit - rounding_mps;
        const live = compass orelse (if (self.following) course else null);
        if (live) |deg| self.hull_deg = deg;
        return live;
    }
};

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

const t = std.testing;

fn kn(v: f64) f64 {
    return v * knot_mps;
}

test "the hull follows the course under way and stands still at anchor" {
    var b = Bow{};
    try t.expectEqual(@as(?f64, 140), b.update(null, 140, kn(5)));
    try t.expectEqual(@as(?f64, null), b.update(null, 311, kn(0.3)));
    try t.expectEqual(@as(?f64, null), b.update(null, 27, kn(0.1)));
    try t.expectEqual(@as(f64, 140), b.hull_deg);
}

test "one knot starts it, and only less than 0.7 knots ends it" {
    var b = Bow{};
    try t.expect(b.update(null, 90, kn(0.9)) == null);
    try t.expect(b.update(null, 90, kn(1.0)) != null);
    try t.expect(b.update(null, 91, kn(0.8)) != null);
    try t.expect(b.update(null, 91, kn(0.7)) != null);
    try t.expect(b.update(null, 92, kn(0.6)) == null);
    try t.expect(b.update(null, 92, kn(0.8)) == null);
}

test "a compass goes before the course at each speed" {
    var b = Bow{};
    try t.expectEqual(@as(?f64, 10), b.update(10, 90, kn(5)));
    try t.expectEqual(@as(?f64, 12), b.update(12, 200, kn(0.2)));
    // The compass falls silent at anchor: the hull keeps its last word.
    try t.expect(b.update(null, 200, kn(0.2)) == null);
    try t.expectEqual(@as(f64, 12), b.hull_deg);
}

test "a course with no speed does not turn the hull" {
    var b = Bow{};
    try t.expect(b.update(null, 200, null) == null);
    try t.expect(b.update(null, null, kn(5)) == null);
}

test "a boat at anchor with a compass turns its hull and is not under way" {
    var b = Bow{};
    try t.expectEqual(@as(?f64, 10), b.update(10, null, kn(5)));
    try t.expect(b.under_way);
    try t.expectEqual(@as(?f64, 40), b.update(40, null, kn(0.3)));
    try t.expect(!b.under_way);
    // The current pushes the boat at its anchor, and the line does not blink.
    _ = b.update(41, null, kn(0.8));
    try t.expect(!b.under_way);
    _ = b.update(42, null, kn(1.0));
    try t.expect(b.under_way);
    // With a compass and no speed nobody knows, and the line stays.
    _ = b.update(42, null, null);
    try t.expect(b.under_way);
}
