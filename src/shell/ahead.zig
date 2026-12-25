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
//! - one danger is one sound, and its words follow the boat. While the warning is up, it
//!   sounds again for another danger: one that is at less than half the way of the first,
//!   such as a rock in front of a shoal, or one that lies behind the first;
//! - water that is less deep than the safety contour warns at its edge, and not inside:
//!   one who goes in did hear it. The next such water does warn;
//! - buoys and areas with a rule are in no warning. A beacon is a post in the ground, so
//!   it is in one when it stands close to the line of the boat.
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
    /// The least distance from the line of the boat, in meters
    near: f64 = 0,
    /// An aid that stands on the ground: a beacon or a light vessel. See `fixed`.
    fixed: bool = false,
};

/// If an aid of this class is hard to hit and goes nowhere.
pub fn fixed(class: []const u8) bool {
    for ([_][]const u8{ "BCNCAR", "BCNISD", "BCNLAT", "BCNSAW", "BCNSPP", "LITVES" }) |c| if (std.mem.eql(u8, c, class)) return true;
    return false;
}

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
    /// How close to the line a beacon is in the way. A channel goes near to many.
    beacon: f64 = 5,
    /// The least looks between two sounds of one warning
    between: u16 = 5,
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
    /// The meters that are left to the danger of the last sound, by the speed of the boat,
    /// and the looks since then
    left: f64 = 0,
    since: u16 = 0,
    /// In how many looks the nearest find was at less than half of that, and far behind it
    less: u8 = 0,
    more: u8 = 0,
    /// Where the nearest find of the look before must be now, and for how many looks
    /// another one is the nearest, after the boat reached the one of the sound
    follow: f64 = 0,
    other: u8 = 0,

    /// One look. True when the warning sounds: it is new, or a find is much nearer.
    pub fn look(w: *Watch, b: Boat, finds: []const Find, s: Settings) bool {
        w.state.blind = null;
        w.since +|= 1;
        const went = b.speed * @as(f64, look_ms) / 1000;
        w.left = @max(0, w.left - went);
        w.follow = @max(0, w.follow - went);
        var near: ?Find = null;
        for (finds) |f| {
            switch (f.kind) {
                .no_survey, .no_chart, .coarse => if (w.state.blind == null) {
                    w.state.blind = f.along;
                    w.state.blind_kind = f.kind;
                },
                else => {},
            }
            if (!counts(f, s) or f.along > b.speed * s.seconds) continue;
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
        if (!up) return w.sound(f.along);

        // The way to a danger that is near changes with each error of the GPS.
        const slack = b.speed * 10;
        w.less = if (f.along < w.left / 2 and w.left - f.along > slack) w.less +| 1 else 0;
        w.more = if (f.along > w.left * 2 + slack) w.more +| 1 else 0;
        const reached = w.left < slack;
        // The nearest find jumps away from the boat when the boat comes to it and there is
        // one behind it, however close. A jump back is a find that one look had missed.
        const jump = 5 + 2 * went;
        if (reached and f.along > w.follow + jump) {
            w.other = 1;
        } else if (w.other > 0) w.other = if (f.along < w.follow - jump) 0 else w.other +| 1;
        w.follow = f.along;
        if (w.more >= s.looks and !reached) {
            // The boat turned away, and the next danger is farther. It sounds when the boat
            // comes to it as to a new one.
            w.left = f.along;
            w.more = 0;
        }
        if (w.less < s.looks and w.more < s.looks and w.other < s.looks) return false;
        return w.since >= s.between and w.sound(f.along);
    }

    fn sound(w: *Watch, along: f64) bool {
        w.left = along;
        w.since = 0;
        w.less = 0;
        w.more = 0;
        w.other = 0;
        w.follow = along;
        return true;
    }

    /// The boat has no course or no speed to look along.
    pub fn stop(w: *Watch) void {
        w.* = .{};
    }

    fn counts(f: Find, s: Settings) bool {
        return switch (f.kind) {
            // What lies beside the boat in its berth, or the shallow water that it is
            // in, is no news.
            .shoal, .land, .danger, .object, .overhead => f.along > 0,
            .aid => f.fixed and f.along > 0 and f.near <= s.beacon,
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

/// Sails to finds that lie still, for `m` meters, and gives the way at each sound.
fn sail(w: *Watch, m: f64, finds: []const Find, out: []f64) []f64 {
    var n: usize = 0;
    var way: f64 = 0;
    while (way < m) : (way += sailing.speed * @as(f64, look_ms) / 1000) {
        var now: [8]Find = undefined;
        var k: usize = 0;
        for (finds) |f| if (f.until >= way) {
            now[k] = f;
            now[k].along = @max(0, f.along - way);
            k += 1;
        };
        if (!w.look(sailing, now[0..k], .{})) continue;
        out[n] = way;
        n += 1;
    }
    return out[0..n];
}

test "one danger is one sound, and the one behind it is another" {
    var w: Watch = .{};
    var out: [16]f64 = undefined;
    const rock = Find{ .kind = .danger, .along = 500, .until = 500, .value = 1.2 };
    const one = sail(&w, 490, &.{rock}, &out);
    try t.expectEqual(1, one.len);
    // 360 m are 120 seconds, and the third look is 12 m later.
    try t.expectApproxEqAbs(152, one[0], 6);
    try t.expectEqual(Kind.danger, w.state.warning.?.kind);
    try t.expect(w.state.warning.?.seconds < 6);

    w = .{};
    const two = sail(&w, 700, &.{ rock, .{ .kind = .land, .along = 720, .until = 800 } }, &out);
    try t.expectEqual(2, two.len);
    try t.expectApproxEqAbs(515, two[1], 20);
}

test "a rock that comes up in front of a shoal sounds" {
    var w: Watch = .{};
    const shoal = Find{ .kind = .shoal, .along = 330 };
    var sounds: usize = 0;
    for (0..9) |_| sounds += @intFromBool(w.look(sailing, &.{shoal}, .{}));
    try t.expectEqual(1, sounds);
    for (0..3) |_| sounds += @intFromBool(w.look(sailing, &.{ shoal, .{ .kind = .danger, .along = 75 } }, .{}));
    try t.expectEqual(2, sounds);
    try t.expectEqual(Kind.danger, w.state.warning.?.kind);
}

test "a shoal close behind the first one sounds" {
    // From Iris: a gap of 10 m, and one of 13 m. tile57 joins what is nearer than 5 m.
    for ([_]f64{ 280, 283, 276 }) |from| {
        var w: Watch = .{};
        var out: [16]f64 = undefined;
        const ways = sail(&w, 279, &.{ .{ .kind = .shoal, .along = 240, .until = 270 }, .{ .kind = .shoal, .along = from, .until = 350 } }, &out);
        try t.expectEqual(2, ways.len);
        try t.expect(ways[1] > 235 and ways[1] < 260);
    }
}

test "the next shoal sounds while the boat is still in the first one" {
    var w: Watch = .{};
    var out: [16]f64 = undefined;
    // From Iris: the boat starts in a shoal of 60 m, and the next one is from 70 to 150 m.
    const ways = sail(&w, 69, &.{ .{ .kind = .shoal, .along = 0, .until = 60 }, .{ .kind = .shoal, .along = 70, .until = 150 } }, &out);
    try t.expect(ways.len >= 1);
    try t.expect(ways[0] < 15);
}

test "a beacon sounds near to the line, and a buoy never" {
    for ([_]struct { near: f64, class: []const u8, n: usize }{ .{ .near = 2, .class = "BCNLAT", .n = 1 }, .{ .near = 9, .class = "BCNLAT", .n = 0 }, .{ .near = 0, .class = "BOYLAT", .n = 0 } }) |c| {
        var w: Watch = .{};
        var sounds: usize = 0;
        for (0..9) |_| sounds += @intFromBool(w.look(sailing, &.{.{ .kind = .aid, .along = 100, .near = c.near, .fixed = fixed(c.class) }}, .{}));
        try t.expectEqual(c.n, sounds);
    }
}

test "a bow that turns past a pier says nothing" {
    var w: Watch = .{};
    const pier = [_]Find{.{ .kind = .land, .along = 60 }};
    for (0..2) |_| try t.expect(!w.look(sailing, &pier, .{}));
    try t.expect(!w.look(sailing, &.{}, .{}));
    for (0..2) |_| try t.expect(!w.look(sailing, &pier, .{}));
    try t.expectEqual(null, w.state.warning);
}

test "a warning stays when one look misses it, and a danger that is a little nearer makes no sound" {
    var w: Watch = .{};
    for (0..3) |_| _ = w.look(sailing, &.{.{ .kind = .land, .along = 200 }}, .{});
    for (0..4) |_| try t.expect(!w.look(sailing, &.{}, .{}));
    try t.expect(!w.look(sailing, &.{ .{ .kind = .shoal, .along = 120 }, .{ .kind = .land, .along = 190 } }, .{}));
    try t.expectEqual(Kind.shoal, w.state.warning.?.kind);
    for (0..5) |_| _ = w.look(sailing, &.{}, .{});
    try t.expectEqual(null, w.state.warning);
}

test "in shallow water the shallow water is no news, but a rock is" {
    var w: Watch = .{};
    const here = Find{ .kind = .shoal, .along = 0 };
    for (0..9) |_| try t.expect(!w.look(sailing, &.{here}, .{}));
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
