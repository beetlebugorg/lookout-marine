//! When the next frame is, and what to advance before it.
//!
//! The verdict is one of three: render now, wait this long, or stop. A shell
//! drives its display link off it and keeps no numbers of its own.
//!
//! This file is the decision. What it decides about lives in root.zig, which
//! calls in with what it knows.

const std = @import("std");

pub const Verdict = enum(c_int) {
    render = 0,
    /// Nothing to draw yet, and something is loading.
    wait = 1,
    /// Nothing is moving. Stop the loop.
    idle = 2,
};

/// The longest gap a tick may advance by. An app that was in the background
/// for a minute must not advance a fling by a minute.
pub const dt_cap: f64 = 0.05;

/// How many ticks in a row may find nothing to draw before a shell stops. At
/// two, a build that finishes just after a motionless frame is still drawn.
pub const ticks_before_stop: u32 = 2;

/// The poll rate once a shell has stopped. The AIS store coalesces to 2 Hz;
/// this is twice that.
pub const poll_ms: c_int = 250;

pub const Inputs = struct {
    /// Easing a zoom or coasting a fling.
    animating: bool,
    needs_redraw: bool,
    /// A background tessellation is filling in.
    building: bool,
    /// A plugin layer is up, so traffic can arrive with no input behind it.
    plugins_active: bool,
    /// How many ticks in a row found none of the above. `decide` counts it,
    /// and the caller keeps it between ticks.
    ticks_since_change: u32,
};

pub const Step = struct {
    verdict: Verdict,
    wait_ms: c_int = 0,
    /// The new count, for the caller to pass back on the next tick.
    ticks_since_change: u32 = 0,
};

/// The gap since the last tick, capped. A `last_ms` of zero is the first tick
/// of a movement, which advances nothing.
pub fn delta(last_ms: i64, now_ms: i64) f64 {
    if (last_ms == 0 or now_ms <= last_ms) return 0;
    const dt = @as(f64, @floatFromInt(now_ms - last_ms)) / 1000.0;
    return @min(dt, dt_cap);
}

pub fn decide(in: Inputs) Step {
    if (in.animating or in.needs_redraw) return .{ .verdict = .render, .ticks_since_change = 0 };
    // Keep ticking so a finished build appears at once instead of at the
    // mariner's next gesture.
    if (in.building) return .{ .verdict = .wait, .ticks_since_change = 0 };

    const ticks = in.ticks_since_change + 1;
    if (ticks <= ticks_before_stop) return .{ .verdict = .wait, .ticks_since_change = ticks };
    // Plugin traffic has no gesture behind it. Without the slow poll, AIS
    // froze until the mariner touched the trackpad.
    if (in.plugins_active)
        return .{ .verdict = .wait, .wait_ms = poll_ms, .ticks_since_change = ticks };
    return .{ .verdict = .idle, .ticks_since_change = ticks };
}

/// How soon to ask again while a picture of a chart is pending: the second
/// handle's tick rate.
pub const picture_ms: c_int = 100;

/// The step with pending pictures taken into account. A pending picture needs
/// ticks, so a loop about to stop waits `picture_ms` instead, and a slower
/// wait is shortened to it. With none pending the step is unchanged.
pub fn withPictures(step: Step, pending: bool) Step {
    if (!pending) return step;
    return switch (step.verdict) {
        .render => step,
        .wait => if (step.wait_ms <= picture_ms) step else .{
            .verdict = .wait,
            .wait_ms = picture_ms,
            .ticks_since_change = step.ticks_since_change,
        },
        .idle => .{ .verdict = .wait, .wait_ms = picture_ms, .ticks_since_change = step.ticks_since_change },
    };
}

/// The step with own ship taken into account, which walks on between two fixes
/// with nothing behind it. `ms` is how long it needs for a way that a person
/// can see, null when it stands. A slow poll would show it in hops.
pub fn withShip(step: Step, ms: ?c_int) Step {
    const due = ms orelse return step;
    if (step.verdict == .render or (step.verdict == .wait and step.wait_ms <= due)) return step;
    return .{ .verdict = .wait, .wait_ms = due, .ticks_since_change = step.ticks_since_change };
}

/// The step with the signs of the view taken into account, see ct/signs.zig. `ms` is
/// the time in which they want a look, null with nothing to wait for.
pub fn withSigns(step: Step, ms: ?c_int) Step {
    return withShip(step, ms);
}

/// The step with an unwritten change taken into account: the pose, or a
/// setting. A stopped loop asks nothing, so the last pan before a mariner sits
/// down to read never reached the disk. `ms` is how long until the change may
/// be written, null with none. A step that already comes back is unchanged.
pub fn withUnsaved(step: Step, ms: ?i64) Step {
    const due = ms orelse return step;
    if (step.verdict != .idle) return step;
    return .{
        .verdict = .wait,
        .wait_ms = @intCast(std.math.clamp(due, 1, 60_000)),
        .ticks_since_change = step.ticks_since_change,
    };
}

// ---- tests ---------------------------------------------------------------------

const t = std.testing;

/// The still case, which each test moves one field of.
const still = Inputs{
    .animating = false,
    .needs_redraw = false,
    .building = false,
    .plugins_active = false,
    .ticks_since_change = 0,
};

test "the gap is capped, and the first tick back advances nothing" {
    try t.expectEqual(@as(f64, 0), delta(0, 1000));
    try t.expectEqual(@as(f64, 0.016), delta(1000, 1016));
    try t.expectEqual(dt_cap, delta(1000, 61000));
    // A clock that went backwards is not a negative gap.
    try t.expectEqual(@as(f64, 0), delta(2000, 1000));
}

test "anything moving is a frame, and resets the count" {
    var in = still;
    in.ticks_since_change = 7;
    in.animating = true;
    try t.expectEqual(Verdict.render, decide(in).verdict);
    try t.expectEqual(@as(u32, 0), decide(in).ticks_since_change);

    in.animating = false;
    in.needs_redraw = true;
    try t.expectEqual(Verdict.render, decide(in).verdict);
}

test "a build filling in keeps the loop ticking" {
    var in = still;
    in.ticks_since_change = 7;
    in.building = true;
    const step = decide(in);
    try t.expectEqual(Verdict.wait, step.verdict);
    try t.expectEqual(@as(c_int, 0), step.wait_ms);
    try t.expectEqual(@as(u32, 0), step.ticks_since_change);
}

test "a couple of ticks with nothing to draw pass before the loop stops" {
    var in = still;
    for (0..ticks_before_stop) |_| {
        const step = decide(in);
        try t.expectEqual(Verdict.wait, step.verdict);
        try t.expectEqual(@as(c_int, 0), step.wait_ms);
        in.ticks_since_change = step.ticks_since_change;
    }
    try t.expectEqual(Verdict.idle, decide(in).verdict);
}

test "with plugins up the loop slows down instead of stopping" {
    var in = still;
    in.plugins_active = true;
    in.ticks_since_change = ticks_before_stop + 1;
    const step = decide(in);
    try t.expectEqual(Verdict.wait, step.verdict);
    try t.expectEqual(poll_ms, step.wait_ms);

    // The count keeps growing and the verdict does not change.
    in.ticks_since_change = step.ticks_since_change;
    try t.expectEqual(poll_ms, decide(in).wait_ms);

    // A plugin that wants a frame gets one no matter how high the count is.
    in.ticks_since_change = 400;
    in.needs_redraw = true;
    try t.expectEqual(Verdict.render, decide(in).verdict);
}

test "the verdict values are the ones the header states" {
    try t.expectEqual(@as(c_int, 0), @backingInt(Verdict.render));
    try t.expectEqual(@as(c_int, 1), @backingInt(Verdict.wait));
    try t.expectEqual(@as(c_int, 2), @backingInt(Verdict.idle));
}

test "a pending picture keeps the loop ticking, and with none the step is unchanged" {
    const stop = Step{ .verdict = .idle, .ticks_since_change = 3 };
    try t.expectEqual(stop, withPictures(stop, false));
    const woken = withPictures(stop, true);
    try t.expectEqual(Verdict.wait, woken.verdict);
    try t.expectEqual(picture_ms, woken.wait_ms);
    try t.expectEqual(@as(u32, 3), woken.ticks_since_change);

    const poll = Step{ .verdict = .wait, .wait_ms = poll_ms };
    try t.expectEqual(picture_ms, withPictures(poll, true).wait_ms);
    try t.expectEqual(poll_ms, withPictures(poll, false).wait_ms);

    const now = Step{ .verdict = .wait, .wait_ms = 0 };
    try t.expectEqual(now, withPictures(now, true));
    const frame = Step{ .verdict = .render };
    try t.expectEqual(frame, withPictures(frame, true));
}

test "own ship on its way is asked for in time, and a standing one is not" {
    const stopped = Step{ .verdict = .idle, .ticks_since_change = 3 };
    const poll = Step{ .verdict = .wait, .wait_ms = poll_ms, .ticks_since_change = 3 };
    try t.expectEqual(stopped, withShip(stopped, null));
    try t.expectEqual(poll, withShip(poll, null));
    try t.expectEqual(@as(c_int, 40), withShip(stopped, 40).wait_ms);
    try t.expectEqual(Verdict.wait, withShip(stopped, 40).verdict);
    try t.expectEqual(@as(c_int, 40), withShip(poll, 40).wait_ms);
    // A step that comes sooner keeps its time.
    try t.expectEqual(poll, withShip(poll, 900));
    const frame = Step{ .verdict = .render };
    try t.expectEqual(frame, withShip(frame, 40));
}

test "an unwritten change brings a stopped loop back once" {
    const stopped = Step{ .verdict = .idle, .ticks_since_change = 3 };
    try t.expectEqual(stopped, withUnsaved(stopped, null));
    const step = withUnsaved(stopped, 1200);
    try t.expectEqual(Verdict.wait, step.verdict);
    try t.expectEqual(@as(c_int, 1200), step.wait_ms);
    // The count stands, so the next tick with nothing to write stops again.
    try t.expectEqual(@as(u32, 3), step.ticks_since_change);
    // Overdue is soon, and never at once: 0 is the next picture.
    try t.expectEqual(@as(c_int, 1), withUnsaved(stopped, -5).wait_ms);
    // A loop that comes back anyway keeps its own time.
    const poll = Step{ .verdict = .wait, .wait_ms = poll_ms };
    try t.expectEqual(poll, withUnsaved(poll, 1));
}
