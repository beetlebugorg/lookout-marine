//! The warning of a danger ahead of the boat.
//!
//! This part only decides: where to look, and what to make of the finds of tile57
//! (`tile57_compose_way`). It reads no clock, no chart, and no store, so a recorded track
//! can go through it.
//!
//! The hard part is to be quiet. In a harbor the shore is ahead at each bend, and one who
//! hears an alarm each minute switches it off. So:
//! - the look follows the route while the boat does. The bank straight ahead before a
//!   bend is then no danger. Without a route the look goes along the course, and that one
//!   is short, shortest of all for shallow water and land;
//! - the warning has a time: what the boat reaches later than that is no danger yet;
//! - a find must stay ahead for some looks, so a bow that turns past a pier says nothing;
//! - one danger is one sound, and its words follow the boat. While the warning is up, it
//!   sounds again for another danger: one that is at less than half the way of the first,
//!   such as a rock in front of a shoal, or one that lies behind the first. Dangers that
//!   begin within the way of three looks, some 17 m at 6 knots, are one: nobody steers
//!   between them, and the words go on to the next one;
//! - water that is less deep than the safety contour warns at its edge, and not inside:
//!   one who goes in did hear it. The next such water does warn;
//! - buoys and areas with a rule are in no warning. A beacon is a post in the ground, so
//!   it is in one when it stands close to the line of the boat.
//!
//! - a place that the chart does not show is not a place without a danger. While such a
//!   gap covers the danger of the warning, the warning stays until the boat has turned
//!   from it or is past it.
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
    /// How long before the danger the warning comes: along the route, and along the
    /// course for all but the banks, and for the banks, which are shallow water and land.
    /// Ten tracks through narrow channels and two at rocks gave these numbers.
    seconds: f64 = 120,
    course_seconds: f64 = 60,
    bank_seconds: f64 = 30,
    /// The least speed. A boat that lies at anchor or in a berth has a course that turns
    /// around and says nothing.
    least_speed: f64 = 0.75,
    /// The half width of the way: the beam of a yacht and the error of a GPS
    side: f64 = 10,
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

/// The way that the boat goes. It begins at the boat.
pub const Way = struct {
    points: []const Point,
    /// It goes along the route, and not along the course
    route: bool,
    /// How far to each side the look goes, in meters
    side: f64 = 10,

    /// The time before the danger in which the warning comes
    pub fn seconds(w: Way, kind: Kind, s: Settings) f64 {
        if (w.route) return s.seconds;
        return if (isBank(kind)) s.bank_seconds else s.course_seconds;
    }
};

/// True when the chart says that it does not know this part of the way.
pub fn isGap(kind: Kind) bool {
    return kind == .no_survey or kind == .no_chart or kind == .coarse;
}

/// The meters along the way to the place `q`, or null when it is not on the way: beside
/// it, or behind the boat. The course swings by some degrees, so a far place has more
/// room at its side.
pub fn alongTo(b: Boat, w: Way, q: Point) ?f64 {
    const p: Plane = .{ .b = b };
    const at = p.at(q);
    var before: f64 = 0;
    for (w.points[0 .. w.points.len - 1], 0..) |_, k| {
        const from, const to = p.leg(w.points, k);
        const l = dist(from, to);
        const u = nearest(.{ from[0] - at[0], from[1] - at[1] }, .{ to[0] - at[0], to[1] - at[1] });
        const m = before + l * u;
        if (m > 0 and dist(at, between(from, to, u)) <= w.side + m * 0.1) return m;
        before += l;
    }
    return null;
}

fn isBank(kind: Kind) bool {
    return kind == .shoal or kind == .land;
}

/// Looks a little farther than the time of the settings, so that a find is known when its
/// time comes.
const farther = 10;

/// How far the course can be from the route, in degrees, when the boat follows it
const turn = 30;

/// How far a boat on its route can seem to be from it, in meters
const gps_error = 5;

/// The boat turns this many seconds around a point of its route
const turning = 15;

/// Meters to the east and to the north of the boat, on the plane of Mercator: a leg of a
/// route has one course, so it is a straight line there, also when it is long.
const Plane = struct {
    b: Boat,
    const degree = 111_320.0;

    fn at(p: Plane, q: Point) [2]f64 {
        return p.from(.{ .lon = p.b.lon, .lat = p.b.lat }, q);
    }

    /// The way from one place to another, the shorter one around the world
    fn from(p: Plane, a: Point, q: Point) [2]f64 {
        const m = p.meters();
        return .{ (@mod(q.lon - a.lon + 180, 360) - 180) * m, (north(q.lat) - north(a.lat)) * m };
    }

    /// The two ends of a leg
    fn leg(p: Plane, route: []const Point, k: usize) [2][2]f64 {
        const a = p.at(route[k]);
        const d = p.from(route[k], route[k + 1]);
        return .{ a, .{ a[0] + d[0], a[1] + d[1] } };
    }

    fn back(p: Plane, v: [2]f64) Point {
        const m = p.meters();
        const y = std.math.degreesToRadians(north(p.b.lat) + v[1] / m);
        return .{ .lon = p.b.lon + v[0] / m, .lat = std.math.radiansToDegrees(std.math.atan(std.math.sinh(y))) };
    }

    /// The meters of one degree of longitude, where the boat is
    fn meters(p: Plane) f64 {
        return degree * @cos(std.math.degreesToRadians(p.b.lat));
    }

    fn north(lat: f64) f64 {
        return std.math.radiansToDegrees(std.math.asinh(@tan(std.math.degreesToRadians(std.math.clamp(lat, -85, 85)))));
    }
};

fn dist(a: [2]f64, b: [2]f64) f64 {
    return std.math.hypot(b[0] - a[0], b[1] - a[1]);
}

/// The place on the line from `a` to `b` that is nearest to the boat, from 0 to 1
fn nearest(a: [2]f64, b: [2]f64) f64 {
    const d = [2]f64{ b[0] - a[0], b[1] - a[1] };
    const l = d[0] * d[0] + d[1] * d[1];
    return if (l == 0) 0 else std.math.clamp(-(a[0] * d[0] + a[1] * d[1]) / l, 0, 1);
}

fn between(a: [2]f64, b: [2]f64, u: f64) [2]f64 {
    return .{ a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u };
}

/// The way of the boat, or null when it is too slow to look ahead. `out` holds its points.
///
/// `route` can be empty. `leg` is the leg of the route that the boat was on: the caller
/// keeps it from one look to the next, and sets it to zero for another route.
pub fn findWay(b: Boat, route: []const Point, leg: *usize, out: []Point, s: Settings) ?Way {
    if (!(b.speed >= s.least_speed) or !std.math.isFinite(b.course) or !(@abs(b.lat) < 85)) return null;
    if (onRoute(b, route, leg, out, s)) |w| return w;
    const m = b.speed * (@max(s.course_seconds, s.bank_seconds) + farther);
    const c = std.math.degreesToRadians(b.course);
    out[0] = .{ .lon = b.lon, .lat = b.lat };
    out[1] = Plane.back(.{ .b = b }, .{ m * @sin(c), m * @cos(c) });
    return .{ .points = out[0..2], .route = false, .side = s.side };
}

/// The next part of the route, or null when the boat does not follow it.
fn onRoute(b: Boat, route: []const Point, leg: *usize, out: []Point, s: Settings) ?Way {
    if (route.len < 2) return null;
    const p: Plane = .{ .b = b };
    // Only a leg with the course of the boat counts. At a crossing of the route with
    // itself, the legs after the one of the last look come first.
    const off = @max(20, b.speed * 5);
    var on: ?struct { leg: usize, u: f64, off: f64 } = null;
    const last = route.len - 1;
    for ([_][2]usize{ .{ @min(leg.*, last), @min(leg.* + 3, last) }, .{ 0, last } }) |part| {
        for (part[0]..part[1]) |k| {
            const from, const to = p.leg(route, k);
            const u = nearest(from, to);
            const d = dist(.{ 0, 0 }, between(from, to, u));
            if (!(d <= off) or !heads(p, route, k, u)) continue;
            // The end of one leg is the start of the next one. The next one it is.
            if (on == null or d < on.?.off + 0.01) on = .{ .leg = k, .u = u, .off = d };
        }
        if (on != null) break;
    }
    const here = on orelse return null;
    leg.* = here.leg;

    const need = b.speed * (s.seconds + farther);
    // A boat beside its route can go on beside it, onto a rock that the route avoids. So
    // the look has room for both. The first meters are the error of the GPS.
    const side = s.side + @max(0, here.off - gps_error);
    const first = p.leg(route, here.leg);
    const start = between(first[0], first[1], here.u);
    out[0] = .{ .lon = b.lon, .lat = b.lat };
    var n: usize = 1;
    var left = need;
    var from = start;
    // The boat comes back to its line at a small angle, and it cuts no corner.
    var skip = here.off * 4;
    for (route[here.leg + 1 ..]) |q| {
        const to = p.at(q);
        const l = dist(from, to);
        if (n == 1 and skip > 1 and skip < @min(l, left)) {
            if (n == out.len) return null;
            out[n] = p.back(between(from, to, skip / l));
            n += 1;
        }
        skip = 0;
        if (n == out.len) return null;
        if (l >= left) {
            out[n] = p.back(between(from, to, left / l));
            return .{ .points = out[0 .. n + 1], .route = true, .side = side };
        }
        left -= l;
        from = to;
        // tile57 takes no leg without a length.
        if (l < 0.5) continue;
        out[n] = q;
        n += 1;
    }
    // Nobody knows where the boat goes after the end of its route.
    if (n < 2 or need - left < b.speed * s.bank_seconds) return null;
    return .{ .points = out[0..n], .route = true, .side = side };
}

/// If the course of the boat is one of the route. Near to a point of the route, it can be
/// each one from the leg before it to the leg after it.
fn heads(p: Plane, route: []const Point, leg: usize, u: f64) bool {
    const course = p.b.course;
    const from, const to = p.leg(route, leg);
    const now = bearing(from, to) orelse course;
    if (@abs(angle(now, course)) <= turn) return true;
    const near = p.b.speed * turning;
    const l = dist(from, to);
    // Back from here, and on from here
    var k = leg;
    var m = l * u;
    while (k > 0 and m < near) {
        k -= 1;
        const a, const b = p.leg(route, k);
        if (bearing(a, b)) |c| if (inside(c, now, course)) return true;
        m += dist(a, b);
    }
    k = leg + 1;
    m = l * (1 - u);
    while (k + 1 < route.len and m < near) : (k += 1) {
        const a, const b = p.leg(route, k);
        if (bearing(a, b)) |c| if (inside(now, c, course)) return true;
        m += dist(a, b);
    }
    return false;
}

fn bearing(a: [2]f64, b: [2]f64) ?f64 {
    if (dist(a, b) < 0.5) return null;
    return std.math.radiansToDegrees(std.math.atan2(b[0] - a[0], b[1] - a[1]));
}

/// From one direction to another, from -180 to 180
fn angle(a: f64, b: f64) f64 {
    return @mod(b - a + 180, 360) - 180;
}

/// If a course lies in the turn from `a` to `b`
fn inside(a: f64, b: f64, course: f64) bool {
    const all = angle(a, b);
    const part = angle(a, course);
    return if (all >= 0) part >= -turn and part <= all + turn else part <= turn and part >= all - turn;
}

pub const State = struct {
    /// The find that the warning is about. It is up while this is not null.
    warning: ?Warning = null,
    /// The chart does not know the way: from here, in meters. Null when it knows it.
    blind: ?f64 = null,
    blind_kind: Kind = .no_chart,
    /// The chart does not show the place of the danger now, so the warning stays.
    hidden: bool = false,
};

/// The course of the last 15 seconds. The bow of a boat in waves swings, and at 18 knots
/// a course that is 3 degrees off goes past a rock that the boat then hits.
pub const Course = struct {
    last: [8]f64 = undefined,
    n: usize = 0,

    /// Takes the course of this look, and gives the mean one.
    pub fn mean(c: *Course, now: f64) f64 {
        if (c.n == c.last.len) {
            std.mem.copyForwards(f64, c.last[0 .. c.n - 1], c.last[1..]);
            c.n -= 1;
        }
        c.last[c.n] = now;
        c.n += 1;
        var e: f64 = 0;
        var n: f64 = 0;
        for (c.last[0..c.n]) |d| {
            e += @sin(std.math.degreesToRadians(d));
            n += @cos(std.math.degreesToRadians(d));
        }
        // A boat that goes around has no mean.
        if (std.math.hypot(e, n) < 0.5 * @as(f64, @floatFromInt(c.n))) return now;
        return @mod(std.math.radiansToDegrees(std.math.atan2(e, n)), 360);
    }
};

pub const Warning = struct {
    kind: Kind,
    along: f64,
    seconds: f64,
    value: f64,
    /// Which one of the finds of this look it is, or null when this look missed it
    find: ?usize = null,
};

pub const Watch = struct {
    seen: u8 = 0,
    missed: u8 = 0,
    state: State = .{},
    /// The meters that are left to the danger of the last sound, by the speed of the boat,
    /// and the looks since then
    left: f64 = 0,
    since: u16 = 0,
    /// It was about shallow water or land
    bank: bool = false,
    /// In how many looks the nearest find was at less than half of that, and far behind it
    less: u8 = 0,
    more: u8 = 0,
    /// Where the nearest find of the look before must be now, and for how many looks
    /// another one is the nearest, after the boat reached the one of the sound
    follow: f64 = 0,
    other: u8 = 0,

    /// One look along `ahead`. True when the warning sounds: it is new, or a find is much nearer.
    /// `gap` has the meters to the danger of the warning when the chart does not show its
    /// place now, and else null.
    pub fn look(w: *Watch, b: Boat, ahead: Way, finds: []const Find, gap: ?f64, s: Settings) bool {
        w.state.blind = null;
        w.state.hidden = false;
        w.since +|= 1;
        const went = b.speed * @as(f64, look_ms) / 1000;
        w.left = @max(0, w.left - went);
        w.follow = @max(0, w.follow - went);
        var near: ?Find = null;
        var nth: usize = 0;
        for (finds, 0..) |f, i| {
            if (isGap(f.kind) and w.state.blind == null) {
                w.state.blind = f.along;
                w.state.blind_kind = f.kind;
            }
            if (!counts(f, s) or f.along > b.speed * ahead.seconds(f.kind, s)) continue;
            if (near == null or f.along < near.?.along) {
                near = f;
                nth = i;
            }
        }
        if (gap) |m| if (w.state.warning) |*warning| if (near == null or near.?.along > m + 5 + 2 * went) {
            // Nobody knows that it is gone. One that lies behind it does not take its place.
            w.missed = 0;
            w.follow = m;
            w.state.hidden = true;
            warning.along = m;
            warning.seconds = m / b.speed;
            warning.find = null;
            return false;
        };
        const f = near orelse {
            w.seen = 0;
            if (w.state.warning) |*warning| warning.find = null else return false;
            w.missed +|= 1;
            if (w.missed >= s.gone) w.state.warning = null;
            return false;
        };
        w.missed = 0;
        w.seen +|= 1;
        const up = w.state.warning != null;
        if (!up and w.seen < s.looks) return false;
        w.state.warning = .{ .kind = f.kind, .along = f.along, .seconds = f.along / b.speed, .value = f.value, .find = nth };
        if (!up) return w.sound(f);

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
        if (w.more >= s.looks and !reached and w.bank and isBank(f.kind)) {
            // The boat turned from one bank to the next, as in each bend of a channel. A
            // rock is another danger, and it sounds.
            w.left = f.along;
            w.more = 0;
        }
        if (w.less < s.looks and w.more < s.looks and w.other < s.looks) return false;
        return w.since >= s.between and w.sound(f);
    }

    fn sound(w: *Watch, f: Find) bool {
        w.left = f.along;
        w.bank = isBank(f.kind);
        w.since = 0;
        w.less = 0;
        w.more = 0;
        w.other = 0;
        w.follow = f.along;
        return true;
    }

    /// The boat has no course or no speed to look along.
    pub fn stop(w: *Watch) void {
        w.* = .{};
    }

    /// If a find can be a warning
    pub fn counts(f: Find, s: Settings) bool {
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
    var leg: usize = 0;
    var out: [8]Point = undefined;
    const w = findWay(sailing, &.{}, &leg, &out, .{}).?;
    try t.expect(!w.route and w.points.len == 2);
    const e = w.points[1];
    try t.expectApproxEqAbs(38.97, e.lat, 1e-9);
    try t.expectApproxEqAbs(210.0, (e.lon + 76.45) * 111_320 * @cos(std.math.degreesToRadians(38.97)), 0.5);
    for ([_]f64{ 0, 0.5, std.math.nan(f64) }) |speed| {
        var b = sailing;
        b.speed = speed;
        try t.expectEqual(null, findWay(b, &.{}, &leg, &out, .{}));
    }
}

/// Along a route, where all has the same time
const routed: Way = .{ .points = &.{}, .route = true };

/// A place in meters from the boat `sailing`
fn place(east: f64, north: f64) Point {
    return Plane.back(.{ .b = sailing }, .{ east, north });
}

fn boatAt(east: f64, north: f64, course: f64) Boat {
    const q = place(east, north);
    return .{ .lon = q.lon, .lat = q.lat, .course = course, .speed = 3 };
}

test "the look follows the route around a bend, and the course when the boat leaves it" {
    // East for 300 m, and then north for 1000 m
    const route = [_]Point{ place(0, 0), place(300, 0), place(300, 1000) };
    var out: [8]Point = undefined;
    const Case = struct { east: f64, north: f64, course: f64, route: bool };
    for ([_]Case{
        .{ .east = 100, .north = 3, .course = 88, .route = true },
        .{ .east = 280, .north = 0, .course = 90, .route = true },
        // In the turn
        .{ .east = 295, .north = 8, .course = 45, .route = true },
        .{ .east = 303, .north = 20, .course = 2, .route = true },
        // It did not turn, it goes across, it goes back, and it is too far off
        .{ .east = 330, .north = 0, .course = 90, .route = false },
        .{ .east = 100, .north = 0, .course = 180, .route = false },
        .{ .east = 100, .north = 0, .course = 270, .route = false },
        .{ .east = 100, .north = 40, .course = 90, .route = false },
        // The end of the route is near
        .{ .east = 300, .north = 930, .course = 0, .route = false },
    }) |c| {
        var leg: usize = 0;
        const b = boatAt(c.east, c.north, c.course);
        const w = findWay(b, &route, &leg, &out, .{}).?;
        errdefer std.debug.print("at {d} {d} on {d}\n", .{ c.east, c.north, c.course });
        try t.expectEqual(c.route, w.route);
        if (c.east == 100 and c.north == 3) try t.expectEqual(10, w.side);
        // The way begins at the boat and has the length of the time of the look.
        try t.expectApproxEqAbs(b.lon, w.points[0].lon, 1e-9);
        const p: Plane = .{ .b = b };
        var m: f64 = 0;
        for (w.points[1..], w.points[0 .. w.points.len - 1]) |to, from| m += dist(p.at(from), p.at(to));
        try t.expectApproxEqAbs(@as(f64, if (c.route) 390 else 210), m, @as(f64, if (c.route) 25 else 1));
    }
}

test "a boat beside its route looks as far to the side as it is off" {
    // From Tess: 15 m beside the route, and a rock lies ahead of the boat.
    const route = [_]Point{ place(0, 0), place(1000, 0) };
    var out: [8]Point = undefined;
    var leg: usize = 0;
    const w = findWay(boatAt(100, 15, 90), &route, &leg, &out, .{}).?;
    try t.expect(w.route);
    try t.expectApproxEqAbs(20, w.side, 0.1);
}

test "a route that crosses itself stays on its leg, and the 180th meridian is no end" {
    // A loop: east along the start, around, and south over the first leg
    const loop = [_]Point{ place(-500, 0), place(500, 0), place(500, 500), place(0, 500), place(0, -500) };
    var out: [8]Point = undefined;
    var leg: usize = 0;
    var w = findWay(boatAt(0, 1, 90), &loop, &leg, &out, .{}).?;
    try t.expect(w.route and leg == 0);
    leg = 3;
    w = findWay(boatAt(1, 0, 180), &loop, &leg, &out, .{}).?;
    try t.expect(w.route and leg == 3);

    const line = [_]Point{ .{ .lon = 179.99, .lat = 0 }, .{ .lon = -179.98, .lat = 0 } };
    leg = 0;
    // From Iris: this leg does not go around the world, past a boat at the longitude 0.
    try t.expect(!findWay(.{ .lon = 0, .lat = 0, .course = 270, .speed = 3 }, &line, &leg, &out, .{}).?.route);
    w = findWay(.{ .lon = 179.999, .lat = 0, .course = 90, .speed = 3 }, &line, &leg, &out, .{}).?;
    try t.expect(w.route);
}

test "along the course a bank warns later than a rock, and a rock later than along the route" {
    const course: Way = .{ .points = &.{}, .route = false };
    for ([_]struct { way: Way, kind: Kind, seconds: f64 }{ .{ .way = course, .kind = .shoal, .seconds = 30 }, .{ .way = course, .kind = .danger, .seconds = 60 }, .{ .way = routed, .kind = .shoal, .seconds = 120 } }) |c| {
        var w: Watch = .{};
        var left: f64 = 500;
        while (!w.look(sailing, c.way, &.{.{ .kind = c.kind, .along = left }}, null, .{})) left -= 6;
        try t.expectApproxEqAbs(c.seconds * 3, left, 20);
    }
}

test "a boat keeps to its route over a crossing, and on a leg of 60 miles" {
    // From Iris: the leg that comes back is nearer than the one of the boat for some looks.
    const loop = [_]Point{ place(-500, 0), place(500, 0), place(0, 500), place(0, -500) };
    var out: [8]Point = undefined;
    var leg: usize = 0;
    var x: f64 = -60;
    while (x <= 60) : (x += 6) {
        try t.expect(findWay(boatAt(x, 8, 90), &loop, &leg, &out, .{}).?.route);
        try t.expectEqual(0, leg);
    }
    // One course goes over the middle of the Mercator map, and not of the degrees.
    const long = [_]Point{ .{ .lon = -76, .lat = 38 }, .{ .lon = -75, .lat = 39 } };
    leg = 0;
    const w = findWay(.{ .lon = -75.5, .lat = 38.50175, .course = 38, .speed = 3 }, &long, &leg, &out, .{}).?;
    try t.expect(w.route and w.side == 10);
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
        if (!w.look(sailing, routed, now[0..k], null, .{})) continue;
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
    for (0..9) |_| sounds += @intFromBool(w.look(sailing, routed, &.{shoal}, null, .{}));
    try t.expectEqual(1, sounds);
    for (0..3) |_| sounds += @intFromBool(w.look(sailing, routed, &.{ shoal, .{ .kind = .danger, .along = 75 } }, null, .{}));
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

test "after a turn a rock sounds, and the next bank does not" {
    // From Iris: a shoal sounds, the boat turns for some looks, and a rock is ahead.
    for ([_]struct { kind: Kind, n: usize }{ .{ .kind = .danger, .n = 2 }, .{ .kind = .land, .n = 1 } }) |c| {
        for (0..5) |empty| {
            var w: Watch = .{};
            var sounds: usize = 0;
            for ([_]f64{ 90, 84, 78 }) |m| sounds += @intFromBool(w.look(sailing, routed, &.{.{ .kind = .shoal, .along = m }}, null, .{}));
            for (0..empty) |_| sounds += @intFromBool(w.look(sailing, routed, &.{}, null, .{}));
            var m: f64 = 174;
            while (m > 5) : (m -= 6) sounds += @intFromBool(w.look(sailing, routed, &.{.{ .kind = c.kind, .along = m }}, null, .{}));
            try t.expectEqual(c.n, sounds);
        }
    }
}

test "the mean course is steady in waves, and goes over north" {
    var c: Course = .{};
    var m: f64 = 0;
    for (0..40) |i| {
        const swing = 6 * @sin(@as(f64, @floatFromInt(i)) * 2.1);
        m = c.mean(@mod(359 + swing, 360));
        const off = @mod(m - 359 + 180, 360) - 180;
        if (i >= 8) try t.expect(@abs(off) < 1);
    }
    // Eight looks after a turn it is the new course.
    for (0..8) |_| m = c.mean(90);
    try t.expectApproxEqAbs(90, m, 0.01);
    // A course that goes around.
    c = .{};
    for (0..8) |i| m = c.mean(@as(f64, @floatFromInt(i)) * 45);
    try t.expectApproxEqAbs(315, m, 0.01);
}

test "a beacon sounds near to the line, and a buoy never" {
    for ([_]struct { near: f64, class: []const u8, n: usize }{ .{ .near = 2, .class = "BCNLAT", .n = 1 }, .{ .near = 9, .class = "BCNLAT", .n = 0 }, .{ .near = 0, .class = "BOYLAT", .n = 0 } }) |c| {
        var w: Watch = .{};
        var sounds: usize = 0;
        for (0..9) |_| sounds += @intFromBool(w.look(sailing, routed, &.{.{ .kind = .aid, .along = 100, .near = c.near, .fixed = fixed(c.class) }}, null, .{}));
        try t.expectEqual(c.n, sounds);
    }
}

test "a bow that turns past a pier says nothing" {
    var w: Watch = .{};
    const pier = [_]Find{.{ .kind = .land, .along = 60 }};
    for (0..2) |_| try t.expect(!w.look(sailing, routed, &pier, null, .{}));
    try t.expect(!w.look(sailing, routed, &.{}, null, .{}));
    for (0..2) |_| try t.expect(!w.look(sailing, routed, &pier, null, .{}));
    try t.expectEqual(null, w.state.warning);
}

test "a warning stays when one look misses it, and a danger that is a little nearer makes no sound" {
    var w: Watch = .{};
    for (0..3) |_| _ = w.look(sailing, routed, &.{.{ .kind = .land, .along = 200 }}, null, .{});
    for (0..4) |_| try t.expect(!w.look(sailing, routed, &.{}, null, .{}));
    try t.expect(!w.look(sailing, routed, &.{ .{ .kind = .shoal, .along = 120 }, .{ .kind = .land, .along = 190 } }, null, .{}));
    try t.expectEqual(Kind.shoal, w.state.warning.?.kind);
    for (0..5) |_| _ = w.look(sailing, routed, &.{}, null, .{});
    try t.expectEqual(null, w.state.warning);
}

test "in shallow water the shallow water is no news, but a rock is" {
    var w: Watch = .{};
    const here = Find{ .kind = .shoal, .along = 0 };
    for (0..9) |_| try t.expect(!w.look(sailing, routed, &.{here}, null, .{}));
    var sounds: usize = 0;
    for (0..9) |_| sounds += @intFromBool(w.look(sailing, routed, &.{ here, .{ .kind = .danger, .along = 100 } }, null, .{}));
    try t.expectEqual(1, sounds);
}

test "buoys and areas with a rule are no warning, and a way with no chart says so" {
    var w: Watch = .{};
    for (0..9) |_| try t.expect(!w.look(sailing, routed, &.{ .{ .kind = .aid, .along = 20 }, .{ .kind = .area, .along = 30 }, .{ .kind = .no_chart, .along = 250 } }, null, .{}));
    try t.expectEqual(250, w.state.blind.?);
    try t.expectEqual(null, w.state.warning);
}

test "a danger that the chart does not show any more stays, until the boat is past it" {
    const rock: Find = .{ .kind = .danger, .along = 100 };
    const shoal: Find = .{ .kind = .shoal, .along = 160 };
    var w: Watch = .{};
    for (0..3) |_| _ = w.look(sailing, routed, &.{rock}, null, .{});
    // The shoal behind it does not take its place, and is no news now.
    for (0..9) |i| {
        const m = 94 - 6 * @as(f64, @floatFromInt(i));
        try t.expect(!w.look(sailing, routed, &.{shoal}, m, .{}));
        try t.expect(w.state.hidden and w.state.warning.?.kind == .danger);
        try t.expectEqual(m, w.state.warning.?.along);
    }
    // One in front of it does.
    try t.expect(!w.look(sailing, routed, &.{.{ .kind = .danger, .along = 20 }}, 40, .{}));
    try t.expect(!w.state.hidden and w.state.warning.?.along == 20);
    // Past it, five looks with nothing end the warning.
    for (0..5) |_| _ = w.look(sailing, routed, &.{}, null, .{});
    try t.expectEqual(null, w.state.warning);
}

test "a place is on the way in front of the boat and near to its line" {
    const line = [_]Point{ place(0, 0), place(300, 0), place(300, 300) };
    const way: Way = .{ .points = &line, .route = true };
    const Case = struct { east: f64, north: f64, along: ?f64 };
    for ([_]Case{
        .{ .east = 100, .north = 0, .along = 100 },
        .{ .east = 200, .north = 25, .along = 200 },
        .{ .east = 300, .north = 200, .along = 500 },
        // Beside it, behind the boat, and past its end
        .{ .east = 100, .north = 40, .along = null },
        .{ .east = -20, .north = 0, .along = null },
        .{ .east = 300, .north = 500, .along = null },
    }) |c| {
        const got = alongTo(sailing, way, place(c.east, c.north));
        errdefer std.debug.print("{d} {d}: {any}\n", .{ c.east, c.north, got });
        try t.expectEqual(c.along == null, got == null);
        if (c.along) |m| try t.expectApproxEqAbs(m, got.?, 0.5);
    }
}
