//! The depth settings, derived from the boat.
//!
//! The first-run depth step has two questions: the draft, and the clearance
//! the mariner wants under the keel. The four numbers the engine shades water
//! with follow from them. Exported through lookout-shell.h.
//!
//! Every depth crosses the boundary in metres. The unit on screen selects the
//! ladder and the clearances, and sets what the step displays.

const std = @import("std");

/// The international foot, exactly.
pub const metres_per_foot = 0.3048;

/// The contours an S-57 survey draws, in each unit. The safety contour is the
/// first of these at or past the safety depth, because the chart shades on a
/// contour the survey has.
pub const ladder_metres = [_]f64{ 2, 5, 10, 20, 30, 50, 75, 100 };
pub const ladder_feet = [_]f64{ 6, 12, 18, 30, 60, 90, 120, 180, 240, 300 };

/// The clearances offered, round in both units.
pub const clearances_metres = [_]f64{ 0.3, 0.6, 1, 1.5 };
pub const clearances_feet = [_]f64{ 1, 2, 3, 4, 5 };

/// The places for them in a plan. A unit with fewer has a 0 in the rest.
const max_clearances = 5;

fn clearancesOf(feet: bool) []const f64 {
    return if (feet) &clearances_feet else &clearances_metres;
}

fn offered(feet: bool) [max_clearances]f64 {
    var out: [max_clearances]f64 = @splat(0);
    for (clearancesOf(feet), out[0..clearancesOf(feet).len]) |c, *o| o.* = c;
    return out;
}

/// The starting boat, a small keelboat, in the unit on screen. The stored
/// safety depth is no help as a start: it begins at the engine's 10 m, and a
/// draft read back out of that is 9.7 m.
const Boat = struct { draft: f64, clearance: f64 };
const start_metres = Boat{ .draft = 1.7, .clearance = 0.6 };
const start_feet = Boat{ .draft = 5.5, .clearance = 2.0 };

/// The plan, laid out as lookout_depth_plan in lookout-shell.h.
pub const Plan = extern struct {
    draft_m: f64,
    clearance_m: f64,
    draft_rounded_m: f64,
    safety_depth_m: f64,
    shallow_contour_m: f64,
    safety_contour_m: f64,
    deep_contour_m: f64,
    draft: f64,
    clearance: f64,
    safety_depth: f64,
    safety_contour: f64,
    deep_contour: f64,
    clearances: [max_clearances]f64,
    metres_per_unit: f64,
    /// One press of the draft stepper, and the deepest draft the step accepts,
    /// in the unit on screen.
    draft_step: f64,
    draft_max: f64,
};

/// One press of the draft stepper: half a foot, or a tenth of a metre.
const step_feet = 0.5;
const step_metres = 0.1;
/// The deepest draft the step accepts. A ship past it is shaded on the last
/// rung of the ladder anyway.
const max_feet = 100.0;
const max_metres = 30.0;

pub fn ladder(feet: bool) []const f64 {
    return if (feet) &ladder_feet else &ladder_metres;
}

/// The first rung at or past `depth`, or the last rung. A ship deeper than the
/// deepest contour is shaded on that contour.
fn rung(feet: bool, depth: f64) f64 {
    const l = ladder(feet);
    for (l) |r| if (r >= depth) return r;
    return l[l.len - 1];
}

/// How much smaller than asked an offered clearance may be, in metres. It lets
/// 2 ft and 0.6 m stand for each other: the difference is 1 cm.
const clearance_slack_m: f64 = 0.015;

/// The smallest offered clearance that is not under `want`, or the largest one.
/// The nearest one would turn 1 m into 3 ft, which is 8.6 cm less water than
/// the person asked for.
fn offeredClearance(feet: bool, want: f64) f64 {
    const all = clearancesOf(feet);
    const slack = if (feet) clearance_slack_m / metres_per_foot else clearance_slack_m;
    for (all) |c| if (c + slack >= want) return c;
    return all[all.len - 1];
}

/// A value in the unit on screen, cleaned of the error a trip through metres
/// leaves. 5.5 ft is 1.6764 m, and back is 5.4999999 ft.
fn clean(v: f64) f64 {
    return @round(v * 1e6) / 1e6;
}

/// The four settings for a boat, and what the step displays.
///
/// A draft of zero or less, or one that is not finite, stands for the
/// starting boat.
pub fn plan(draft_m: f64, clearance_m: f64, feet: bool) Plan {
    const mpu: f64 = if (feet) metres_per_foot else 1;
    const seeded = !(draft_m > 0) or !std.math.isFinite(draft_m);

    const start = if (feet) start_feet else start_metres;
    const step: f64 = if (feet) step_feet else step_metres;
    const most: f64 = if (feet) max_feet else max_metres;
    const draft = if (seeded) start.draft else std.math.clamp(clean(draft_m / mpu), step, most);
    const clearance = if (seeded)
        start.clearance
    else
        offeredClearance(feet, if (std.math.isFinite(clearance_m)) clearance_m / mpu else 0);

    // Draft plus clearance, rounded up to a whole foot or metre. A chart names
    // its depths in whole numbers, and the fraction belongs to the keel rather
    // than to the water.
    const safety_depth = @ceil(clean(draft + clearance));
    const safety_contour = rung(feet, safety_depth);
    // The step does not ask for the deep contour. Twice the safety contour, up
    // the same ladder, so it displays round.
    const deep_contour = rung(feet, safety_contour * 2);

    return .{
        .draft_m = draft * mpu,
        .clearance_m = clearance * mpu,
        .draft_rounded_m = @round(draft * 2) / 2 * mpu,
        .safety_depth_m = safety_depth * mpu,
        // The shallow contour follows the safety depth, which makes the first
        // shade the water the boat cannot cross.
        .shallow_contour_m = safety_depth * mpu,
        .safety_contour_m = safety_contour * mpu,
        .deep_contour_m = deep_contour * mpu,
        .draft = draft,
        .clearance = clearance,
        .safety_depth = safety_depth,
        .safety_contour = safety_contour,
        .deep_contour = deep_contour,
        .clearances = offered(feet),
        .metres_per_unit = mpu,
        .draft_step = step,
        .draft_max = most,
    };
}

// ---- the preview -------------------------------------------------------------

/// The depth step's picture: a seabed falling away from a shore, shaded by the
/// plan. The soundings are the seabed and hold still, and the shading is the
/// mariner's and moves over them. Their depths are multiples of the safety
/// contour, so a sounding keeps its place and its number until the contour
/// steps to the next rung.
///
/// Measured in contours rather than metres because the answers span a dinghy
/// and a ship: a fixed 40 m slope puts a 5 ft contour in the first pixel of the
/// panel and a 30 ft one halfway up it.
pub const preview_segments = 48;
pub const preview_points = preview_segments + 1;
pub const preview_spots = 12;

/// Laid out as lookout_depth_preview in lookout-shell.h. Every coordinate is
/// in a unit square with y down.
pub const Preview = extern struct {
    /// Four lines across the panel, each at x = i / 48: the shore, the safety
    /// depth, the safety contour and the deep contour, in that order.
    y: [4][preview_points]f64,
    spot_x: [preview_spots]f64,
    spot_y: [preview_spots]f64,
    /// A sounding in the unit on screen, rounded up to a whole number.
    spot_sounding: [preview_spots]c_int,
    /// 1 for a sounding at or shallower than the safety depth, which the chart
    /// draws bold.
    spot_bold: [preview_spots]c_int,
};

/// Where the shore meets the water, as a fraction of the panel's height.
const shore_at = 0.14;
/// How steeply the slope falls away. Shallow water gets most of the panel,
/// because that is where both contours fall.
const slope_k = 2.07;

/// Each spot depth, as a multiple of the safety contour, and how far across
/// the panel it stands.
const spots = [preview_spots][2]f64{
    .{ 0.12, 0.28 }, .{ 0.30, 0.68 }, .{ 0.45, 0.14 }, .{ 0.62, 0.50 },
    .{ 0.80, 0.84 }, .{ 1.00, 0.32 }, .{ 1.22, 0.62 }, .{ 1.48, 0.20 },
    .{ 1.78, 0.44 }, .{ 2.12, 0.78 }, .{ 2.50, 0.34 }, .{ 2.85, 0.58 },
};

/// How far up the panel a depth lies. The floor is half again past the deep
/// contour, so the last shade has water in it.
fn reach(floor: f64, d: f64) f64 {
    if (!(floor > 0)) return shore_at;
    const f = std.math.pow(f64, std.math.clamp(d / floor, 0, 1), 1.0 / slope_k);
    return shore_at + (1 - shore_at) * f;
}

/// A point on the line at height `h`, `u` of the way across. Every line is the
/// same shape moved up by its depth, so the lines never cross and each band
/// keeps its share of the panel from edge to edge.
fn lineY(h: f64, u: f64) f64 {
    const wave = 0.055 * @sin(u * std.math.pi * 1.7 + 0.4) + 0.045 * u;
    return 1 - h + wave;
}

pub fn preview(p: Plan) Preview {
    const floor = p.deep_contour * 1.5;
    var out: Preview = undefined;
    const heights = [4]f64{
        shore_at,
        reach(floor, p.safety_depth),
        reach(floor, p.safety_contour),
        reach(floor, p.deep_contour),
    };
    for (heights, 0..) |h, line| {
        for (0..preview_points) |i| {
            const u = @as(f64, @floatFromInt(i)) / preview_segments;
            out.y[line][i] = lineY(h, u);
        }
    }
    for (spots, 0..) |spot, i| {
        const d = p.safety_contour * spot[0];
        out.spot_x[i] = spot[1];
        out.spot_y[i] = lineY(reach(floor, d), spot[1]);
        out.spot_sounding[i] = @intFromFloat(@ceil(d));
        out.spot_bold[i] = @intFromBool(d <= p.safety_depth);
    }
    return out;
}

// ---- tests ------------------------------------------------------------------

const t = std.testing;

/// A plan for a boat measured in the unit on screen.
fn inUnit(draft: f64, clearance: f64, feet: bool) Plan {
    const mpu: f64 = if (feet) metres_per_foot else 1;
    return plan(draft * mpu, clearance * mpu, feet);
}

test "the draft stays between one step and the most the step accepts" {
    try t.expectEqual(@as(f64, 100), inUnit(140, 2, true).draft);
    try t.expectEqual(@as(f64, 30), inUnit(40, 1, false).draft);
    try t.expectEqual(@as(f64, 0.5), inUnit(0.2, 2, true).draft);
    try t.expectEqual(@as(f64, 0.1), inUnit(0.05, 1, false).draft);
    try t.expectEqual(@as(f64, 0.5), inUnit(5, 2, true).draft_step);
    try t.expectEqual(@as(f64, 30), inUnit(5, 1, false).draft_max);
}

test "the safety depth rounds up to a whole unit" {
    try t.expectEqual(@as(f64, 3), inUnit(1.7, 0.6, false).safety_depth);
    try t.expectEqual(@as(f64, 8), inUnit(5.5, 2.0, true).safety_depth);
    // Already whole: the depth stays, in either unit.
    try t.expectEqual(@as(f64, 5), inUnit(4.0, 1.0, false).safety_depth);
    try t.expectEqual(@as(f64, 6), inUnit(4.0, 2.0, true).safety_depth);
    // A hair over still rounds up.
    try t.expectEqual(@as(f64, 6), inUnit(5.01, 0.3, false).safety_depth);
}

test "the safety contour is the first rung at or past the safety depth" {
    try t.expectEqual(@as(f64, 6), rung(true, 5));
    try t.expectEqual(@as(f64, 6), rung(true, 6));
    try t.expectEqual(@as(f64, 12), rung(true, 7));
    try t.expectEqual(@as(f64, 30), rung(true, 19));
    try t.expectEqual(@as(f64, 2), rung(false, 2));
    try t.expectEqual(@as(f64, 5), rung(false, 3));
    try t.expectEqual(@as(f64, 10), rung(false, 10));
    try t.expectEqual(@as(f64, 20), rung(false, 11));
    // Past the last rung, the last rung stands.
    try t.expectEqual(@as(f64, 300), rung(true, 400));
    try t.expectEqual(@as(f64, 100), rung(false, 500));
}

test "the deep contour is always deeper than the safety contour" {
    for (ladder_metres[0 .. ladder_metres.len - 1]) |r| {
        try t.expect(rung(false, r * 2) > r);
    }
    for (ladder_feet[0 .. ladder_feet.len - 1]) |r| {
        try t.expect(rung(true, r * 2) > r);
    }
}

test "the whole chain for a keelboat and a ship" {
    const keelboat = inUnit(1.7, 0.6, false);
    try t.expectEqual(@as(f64, 3), keelboat.safety_depth);
    try t.expectEqual(@as(f64, 5), keelboat.safety_contour);
    try t.expectEqual(@as(f64, 10), keelboat.deep_contour);

    const ship = inUnit(38, 5, true);
    try t.expectEqual(@as(f64, 43), ship.safety_depth);
    try t.expectEqual(@as(f64, 60), ship.safety_contour);
    try t.expectEqual(@as(f64, 120), ship.deep_contour);

    const eleven = inUnit(11, 1.5, false);
    try t.expectEqual(@as(f64, 13), eleven.safety_depth);
    try t.expectEqual(@as(f64, 20), eleven.safety_contour);
    try t.expectEqual(@as(f64, 50), eleven.deep_contour);

    const thirty = inUnit(30, 1.5, false);
    try t.expectEqual(@as(f64, 50), thirty.safety_contour);
    try t.expectEqual(@as(f64, 100), thirty.deep_contour);
}

test "the engine is given metres" {
    const p = inUnit(5.5, 2, true);
    try t.expectApproxEqAbs(@as(f64, 8 * 0.3048), p.safety_depth_m, 1e-12);
    try t.expectApproxEqAbs(@as(f64, 12 * 0.3048), p.safety_contour_m, 1e-12);
    try t.expectApproxEqAbs(@as(f64, 30 * 0.3048), p.deep_contour_m, 1e-12);
    try t.expectEqual(@as(f64, 0.3048), p.metres_per_unit);
    try t.expectEqual(@as(f64, 1), inUnit(1.7, 0.6, false).metres_per_unit);
}

test "the shallow contour follows the safety depth" {
    const p = inUnit(1.7, 0.6, false);
    try t.expectEqual(p.safety_depth_m, p.shallow_contour_m);
    const f = inUnit(5.5, 2, true);
    try t.expectEqual(f.safety_depth_m, f.shallow_contour_m);
}

test "no draft is the starting keelboat" {
    const m = plan(0, 0, false);
    try t.expectEqual(@as(f64, 1.7), m.draft);
    try t.expectEqual(@as(f64, 0.6), m.clearance);
    try t.expectEqual(@as(f64, 3), m.safety_depth);
    const f = plan(std.math.nan(f64), 0, true);
    try t.expectEqual(@as(f64, 5.5), f.draft);
    try t.expectEqual(@as(f64, 2), f.clearance);
    try t.expectEqual(@as(f64, 8), f.safety_depth);
    try t.expectEqual(@as(f64, 12), f.safety_contour);
    try t.expectEqual(@as(f64, 30), f.deep_contour);
}

test "the clearance snaps to one the unit offers" {
    // 0.6 m is about 2 ft, and 2 ft is one of the choices.
    try t.expectEqual(@as(f64, 2), plan(1, 0.6, true).clearance);
    // 3 ft is about 0.9 m, and the next metric choice is 1.
    try t.expectEqual(@as(f64, 1), plan(1, 3 * metres_per_foot, false).clearance);
    // Beyond either end, the end choice is used.
    try t.expectEqual(@as(f64, 5), plan(1, 99, true).clearance);
    try t.expectEqual(@as(f64, 0.3), plan(1, 0, false).clearance);
    try t.expectEqual(@as(f64, 5), plan(1, 99, true).clearances[4]);
    // Meters have four choices, and a 0 in the last place.
    try t.expectEqual([5]f64{ 0.3, 0.6, 1, 1.5, 0 }, plan(1, 1, false).clearances);
}

test "a change of unit never takes water from under the keel" {
    // 1 m is 3.28 ft, so 3 ft is less than the person asked for.
    try t.expectEqual(@as(f64, 4), plan(1, 1, true).clearance);
    // Each choice survives the way to the other unit with at most the slack
    // lost. The largest one of feet, 5 ft, has only 1.5 m to go to.
    for (clearances_metres) |c| {
        try t.expect(plan(1, c, true).clearance_m >= c - clearance_slack_m);
    }
    for (clearances_feet[0..4]) |c| {
        const m = c * metres_per_foot;
        try t.expect(plan(1, m, false).clearance_m >= m - clearance_slack_m);
    }
    // More changes of the unit do not make it grow without an end.
    var m: f64 = 1;
    for (0..6) |i| m = plan(1, m, i % 2 == 0).clearance_m;
    try t.expectApproxEqAbs(@as(f64, 1.5), m, 0.03);
}

test "a change of unit rounds the draft to half a unit" {
    // 1.7 m is 5.577 ft, to the nearest half.
    const f = plan(1.7, 0.6, true);
    try t.expectApproxEqAbs(@as(f64, 5.5 * metres_per_foot), f.draft_rounded_m, 1e-12);
    try t.expectEqual(@as(f64, 2), f.clearance);
    // 5.5 ft is 1.676 m, to the nearest half.
    const m = plan(f.draft_rounded_m, f.clearance_m, false);
    try t.expectEqual(@as(f64, 1.5), m.draft_rounded_m);
    try t.expectEqual(@as(f64, 0.6), m.clearance);
}

test "a draft in feet survives the trip through metres" {
    const p = inUnit(5.5, 2, true);
    try t.expectEqual(@as(f64, 5.5), p.draft);
    try t.expectEqual(@as(f64, 2), p.clearance);
}

test "the ladders climb" {
    for ([_][]const f64{ &ladder_metres, &ladder_feet }) |l| {
        try t.expect(l[0] > 0);
        for (l[0 .. l.len - 1], l[1..]) |a, b| try t.expect(a < b);
    }
}

test "the preview's lines stack shore, safety depth, safety contour, deep contour" {
    const v = preview(inUnit(5.5, 2, true));
    for (0..preview_points) |i| {
        // y is down, so a deeper line sits higher on the panel.
        try t.expect(v.y[0][i] > v.y[1][i]);
        try t.expect(v.y[1][i] > v.y[2][i]);
        try t.expect(v.y[2][i] > v.y[3][i]);
    }
    try t.expectApproxEqAbs(@as(f64, 1 - 0.14 + 0.055 * @sin(0.4)), v.y[0][0], 1e-12);
}

test "the preview's soundings are multiples of the safety contour, bold when unsafe" {
    const p = inUnit(5.5, 2, true);
    const v = preview(p);
    // 5.5 ft and 2 ft: safety depth 8 ft, safety contour 12 ft.
    try t.expectEqual(@as(c_int, 2), v.spot_sounding[0]); // 12 x 0.12, rounded up
    try t.expectEqual(@as(c_int, 1), v.spot_bold[0]);
    try t.expectEqual(@as(c_int, 12), v.spot_sounding[5]);
    try t.expectEqual(@as(c_int, 0), v.spot_bold[5]);
    try t.expectEqual(@as(f64, 0.32), v.spot_x[5]);
}
