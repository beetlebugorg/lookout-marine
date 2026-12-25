//! The warning of a danger ahead of the boat.
//!
//! This part only decides: where to look, and what to make of the finds of tile57
//! (`tile57_compose_way`). It reads no clock, no chart, and no store, so a recorded track
//! can go through it.
//!
//! The hard part is to be quiet. In a harbor the shore is ahead at each bend, and one who
//! hears an alarm each minute switches it off. So:
//! - the warning has a time: what the boat reaches later than that is no danger yet;
//! - a find must stay ahead for some looks, so a bow that turns past a pier says nothing;
//! - one warning is one sound: while it is up, other finds only change its words;
//! - water that is less deep than the safety contour warns at its edge, and not inside:
//!   one who goes in did hear it;
//! - buoys and areas with a rule are in no warning.
//!
//! No warning does not say that the way is safe. `State.blind` says that the chart does
//! not know the way.

const std = @import("std");

/// The numbers of tile57_way_kind
pub const Kind = enum(c_int) { shoal = 1, land = 2, danger = 3, object = 4, overhead = 5, aid = 6, area = 7, no_survey = 8, no_chart = 9, coarse = 10, _ };

pub const Find = struct {
    kind: Kind,
    /// Meters from the boat to the find, and to its end
    along: f64,
    until: f64 = 0,
    /// The least depth or the clearance, NaN when it is not known
    value: f64 = std.math.nan(f64),
};

pub const Boat = struct {
    lon: f64,
    lat: f64,
    /// Over the ground: degrees true, and meters each second
    course: f64,
    speed: f64,
};

pub const Settings = struct {
    /// How long before the danger the warning comes
    seconds: f64 = 120,
    /// The least speed. A boat that lies at anchor or in a berth has a course that turns
    /// around and says nothing.
    least_speed: f64 = 0.75,
    /// The half width of the way: the beam of a yacht and the error of a GPS
    side: f64 = 20,
    /// In how many looks a find must be ahead before it is a warning, and for how many
    /// it must be gone before the warning ends
    looks: u8 = 3,
    gone: u8 = 5,
};

/// The time between two looks. Slower ones take a danger later, by `looks` times this.
pub const look_ms: i64 = 2_000;

pub const Point = struct { lon: f64, lat: f64 };

/// The end of the way that the boat goes in the time of the settings, or null when it is
/// too slow to look ahead. It looks a little farther, so that a find is known when its
/// time comes.
pub fn end(b: Boat, s: Settings) ?Point {
    if (!(b.speed >= s.least_speed) or !std.math.isFinite(b.course) or !(@abs(b.lat) < 85)) return null;
    const m = b.speed * (s.seconds + 10);
    const c = std.math.degreesToRadians(b.course);
    const meter = 1.0 / 111_320.0;
    return .{ .lat = b.lat + m * @cos(c) * meter, .lon = b.lon + m * @sin(c) * meter / @cos(std.math.degreesToRadians(b.lat)) };
}

pub const State = struct {
    /// The find that the warning is about. It is up while this is not null.
    warning: ?Warning = null,
    /// The chart does not know the way: from here, in meters. Null when it knows it.
    blind: ?f64 = null,
    blind_kind: Kind = .no_chart,
};

pub const Warning = struct {
    kind: Kind,
    along: f64,
    seconds: f64,
    value: f64,
};

pub const Watch = struct {
    seen: u8 = 0,
    missed: u8 = 0,
    state: State = .{},
    /// The boat is in water that is less deep than the safety contour.
    inside: bool = false,

    /// One look. True when a new warning is up, and that is the one sound.
    pub fn look(w: *Watch, b: Boat, finds: []const Find, s: Settings) bool {
        w.state.blind = null;
        w.inside = false;
        var near: ?Find = null;
        for (finds) |f| {
            if (f.kind == .shoal and f.along <= 0) w.inside = true;
            switch (f.kind) {
                .no_survey, .no_chart, .coarse => if (w.state.blind == null) {
                    w.state.blind = f.along;
                    w.state.blind_kind = f.kind;
                },
                else => {},
            }
        }
        for (finds) |f| {
            if (!w.counts(f)) continue;
            if (f.along > b.speed * s.seconds) continue;
            if (near == null or f.along < near.?.along) near = f;
        }
        const f = near orelse {
            w.seen = 0;
            if (w.state.warning == null) return false;
            w.missed +|= 1;
            if (w.missed >= s.gone) w.state.warning = null;
            return false;
        };
        w.missed = 0;
        w.seen +|= 1;
        const up = w.state.warning != null;
        if (!up and w.seen < s.looks) return false;
        w.state.warning = .{ .kind = f.kind, .along = f.along, .seconds = f.along / b.speed, .value = f.value };
        return !up;
    }

    /// The boat has no course or no speed to look along.
    pub fn stop(w: *Watch) void {
        w.* = .{};
    }

    fn counts(w: *const Watch, f: Find) bool {
        return switch (f.kind) {
            .shoal => !w.inside,
            // What lies beside the boat in its berth is no news.
            .land, .danger, .object, .overhead => f.along > 0,
            else => false,
        };
    }
};

const t = std.testing;
const sailing: Boat = .{ .lon = -76.45, .lat = 38.97, .course = 90, .speed = 3 };

test "the way goes along the course, and a boat that lies still has none" {
    const e = end(sailing, .{}).?;
    try t.expectApproxEqAbs(38.97, e.lat, 1e-9);
    try t.expectApproxEqAbs(390.0, (e.lon + 76.45) * 111_320 * @cos(std.math.degreesToRadians(38.97)), 0.5);
    for ([_]f64{ 0, 0.5, std.math.nan(f64) }) |speed| {
        var b = sailing;
        b.speed = speed;
        try t.expectEqual(null, end(b, .{}));
    }
}

test "one danger is one sound, and its words follow the boat" {
    var w: Watch = .{};
    var sounds: usize = 0;
    var along: f64 = 500;
    var first: f64 = 0;
    while (along > 6) : (along -= 6) if (w.look(sailing, &.{.{ .kind = .danger, .along = along, .value = 1.2 }}, .{})) {
        sounds += 1;
        first = along;
    };
    try t.expectEqual(1, sounds);
    // 360 m are 120 seconds, and the third look is 12 m later.
    try t.expectApproxEqAbs(348, first, 6);
    try t.expectEqual(Kind.danger, w.state.warning.?.kind);
    try t.expectApproxEqAbs(8.0 / 3.0, w.state.warning.?.seconds, 1.4);
}

test "a bow that turns past a pier says nothing" {
    var w: Watch = .{};
    const pier = [_]Find{.{ .kind = .land, .along = 60 }};
    for (0..2) |_| try t.expect(!w.look(sailing, &pier, .{}));
    try t.expect(!w.look(sailing, &.{}, .{}));
    for (0..2) |_| try t.expect(!w.look(sailing, &pier, .{}));
    try t.expectEqual(null, w.state.warning);
}

test "a warning stays when one look misses it, and a second danger makes no second sound" {
    var w: Watch = .{};
    for (0..3) |_| _ = w.look(sailing, &.{.{ .kind = .land, .along = 200 }}, .{});
    for (0..4) |_| try t.expect(!w.look(sailing, &.{}, .{}));
    try t.expect(!w.look(sailing, &.{ .{ .kind = .shoal, .along = 90 }, .{ .kind = .land, .along = 190 } }, .{}));
    try t.expectEqual(Kind.shoal, w.state.warning.?.kind);
    for (0..5) |_| _ = w.look(sailing, &.{}, .{});
    try t.expectEqual(null, w.state.warning);
}

test "in shallow water the shallow water is no news, but a rock is" {
    var w: Watch = .{};
    const here = Find{ .kind = .shoal, .along = 0 };
    for (0..9) |_| try t.expect(!w.look(sailing, &.{ here, .{ .kind = .shoal, .along = 100 } }, .{}));
    var sounds: usize = 0;
    for (0..9) |_| sounds += @intFromBool(w.look(sailing, &.{ here, .{ .kind = .danger, .along = 100 } }, .{}));
    try t.expectEqual(1, sounds);
}

test "buoys and areas with a rule are no warning, and a way with no chart says so" {
    var w: Watch = .{};
    for (0..9) |_| try t.expect(!w.look(sailing, &.{ .{ .kind = .aid, .along = 20 }, .{ .kind = .area, .along = 30 }, .{ .kind = .no_chart, .along = 250 } }, .{}));
    try t.expectEqual(250, w.state.blind.?);
    try t.expectEqual(null, w.state.warning);
}
