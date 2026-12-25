//! A true heading out of a magnetic one.
//!
//! Most small boats have only a magnetic compass. The chart needs true north,
//! and the difference is the variation of the place: true is magnetic plus
//! variation, with east positive. A GPS or a server says it, seldom the compass.
//!
//! With no variation there is no true heading. A magnetic number that is shown
//! as a true one is wrong by up to twenty degrees and looks right.

const std = @import("std");

/// How long a variation counts after the last time it came. It belongs to the
/// place and not to the moment, so it outlives a GPS that is silent for a
/// while. In one hour a boat of 20 knots makes 20 miles, and the variation
/// changes by less than half a degree on that way in most waters.
pub const variation_age_ms: i64 = 60 * 60 * 1_000;

/// The last variation, with its time.
pub const Variation = struct {
    /// Degrees, east positive. Null before the first one came.
    deg: ?f64 = null,
    at_ms: i64 = 0,

    pub fn set(self: *Variation, deg: f64, at_ms: i64) void {
        self.* = .{ .deg = deg, .at_ms = at_ms };
    }

    /// The variation, or null when there is none or it is too old.
    pub fn get(self: Variation, now_ms: i64) ?f64 {
        return if (now_ms - self.at_ms <= variation_age_ms) self.deg else null;
    }
};

/// Degrees that no compass goes over, with a little room for a full turn in radians.
/// Put onto the compass, 511 reads as a good course of 151, so look before that.
pub const full_turn_deg = 360.01;

/// Degrees true in 0..360, or null when a sensor sends what no compass can.
pub fn trueHeading(magnetic_deg: f64, variation_deg: f64) ?f64 {
    if (!(@abs(magnetic_deg) <= full_turn_deg and @abs(variation_deg) <= 180.0)) return null;
    return @mod(magnetic_deg + variation_deg, 360.0);
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

const t = std.testing;

test "variation west is negative, and the sum stays on the compass" {
    try t.expectApproxEqAbs(@as(f64, 357.7), trueHeading(10.0, -12.3).?, 1e-9);
    try t.expectApproxEqAbs(@as(f64, 4.0), trueHeading(355.0, 9.0).?, 1e-9);
    try t.expectApproxEqAbs(@as(f64, 94.0), trueHeading(101.1, -7.1).?, 1e-9);
}

test "a compass that sends more than one turn gives no true heading" {
    try t.expect(trueHeading(511.0, -7.0) == null);
    try t.expect(trueHeading(101.1, 400.0) == null);
    try t.expect(trueHeading(std.math.nan(f64), 0) == null);
}

test "a variation outlives a silent GPS, and not for ever" {
    var v = Variation{};
    try t.expect(v.get(0) == null);
    v.set(-12.3, 1_000);
    try t.expectEqual(@as(?f64, -12.3), v.get(600_000));
    try t.expectEqual(@as(?f64, -12.3), v.get(1_000 + variation_age_ms));
    try t.expect(v.get(1_001 + variation_age_ms) == null);
}
