//! A long way of the chart to a new view, as one motion of two pictures.
//!
//! A short way is a true glide of the core. On a long one the charts between
//! the two views would load too late, and nobody asked for them. So the core
//! jumps, and the widget moves two pictures under one map: the last one of the
//! old view and the ones of the new view. Nothing else is drawn for the way.
//!
//! - **Closer:** the old picture grows, and the new one comes in over it and grows
//!   on to its size. The place where the way ends is at one point in both.
//! - **Away:** the same in the other direction. The new picture is below from the
//!   start, still grown, and the old one shrinks on it and goes.
//! - **Aside:** the two views share no ground. The old picture leaves by a small
//!   step in the right direction, over the new one.
//! - **Still:** the system asks for less motion. Only the fade is left.
//!
//! No picture grows by more than two zoom levels. With all levels of a long way,
//! one sign of the old chart would fill the screen, as a flash of its color. So
//! the levels between the two are left out, while one picture fades into the
//! other.
//!
//! All lengths are points of the chart widget. This file has no clock and no
//! thread, so a test can take each step.

const std = @import("std");

/// Scale, turn in radians, and shift: what a point of a picture goes through.
pub const Map = struct {
    scale: f64 = 1,
    turn: f64 = 0,
    x: f64 = 0,
    y: f64 = 0,

    pub fn of(m: Map, p: [2]f64) [2]f64 {
        const c = @cos(m.turn) * m.scale;
        const s = @sin(m.turn) * m.scale;
        return .{ c * p[0] - s * p[1] + m.x, s * p[0] + c * p[1] + m.y };
    }

    /// With the scale and the turn, the map that takes `p` to `q`.
    pub fn through(scale: f64, turn: f64, p: [2]f64, q: [2]f64) Map {
        const at = of(.{ .scale = scale, .turn = turn }, p);
        return .{ .scale = scale, .turn = turn, .x = q[0] - at[0], .y = q[1] - at[1] };
    }

    /// First `m`, and then `next`
    pub fn then(m: Map, next: Map) Map {
        return through(m.scale * next.scale, m.turn + next.turn, .{ 0, 0 }, next.of(.{ m.x, m.y }));
    }

    pub fn back(m: Map) Map {
        return through(1 / m.scale, -m.turn, .{ m.x, m.y }, .{ 0, 0 });
    }
};

pub const Kind = enum { closer, away, aside, still };

/// What the chart thread knows of a way: where a point of the old picture lies
/// in the new view.
pub const Way = struct {
    map: Map,
    /// 0 when the system asks for less motion
    seconds: f64,
};

/// One of the two pictures as it shows now
pub const Layer = struct { map: Map, opacity: f64 };

/// More zoom levels than this, or a longer way in lengths of the screen, is a
/// long way. `src/shell/glide.zig` of the core has the same numbers.
const levels = 2.0;
const far = 0.75;

/// If the map from the old view to the new one is a long way on a screen of
/// this size
pub fn long(m: Map, size: [2]f64) bool {
    const mid = middle(size);
    const at = m.back().of(mid);
    return @abs(std.math.log2(m.scale)) > levels or
        std.math.hypot(at[0] - mid[0], at[1] - mid[1]) > far * @max(size[0], size[1]);
}

fn middle(size: [2]f64) [2]f64 {
    return .{ size[0] / 2, size[1] / 2 };
}

pub const Motion = struct {
    way: Way,
    size: [2]f64,
    kind: Kind,
    /// The map of the old picture at the start. It is not the identity when a
    /// new way begins on the way.
    from: Map,
    /// The turn on the shorter side
    turn: f64,
    at: f64 = 0,
    /// The time of the fade on this way, once the new picture is there
    faded: f64 = 0,
    waited: f64 = 0,

    /// The zoom levels that the coarse picture goes through, and those of the other
    /// one. That one shows its edges while it is smaller than the screen.
    const coarse = 2.0;
    const fine = 0.5;
    /// The share of the time in which one picture comes or goes
    const part = 1.0 / 3.0;
    /// A late picture moves the chart by two pictures at most, as the core does.
    const longest = 0.033;
    /// So long the old picture stays when no new one comes. The core holds a
    /// picture for half a second.
    const patience = 0.8;
    const still_seconds = 0.15;
    /// The way aside, in widths of the screen
    const step_aside = 0.1;

    pub fn begin(way: Way, from: Map, size: [2]f64) Motion {
        const mid = middle(size);
        const to = way.map;
        const inside = struct {
            fn f(p: [2]f64, s: [2]f64) bool {
                return p[0] >= 0 and p[1] >= 0 and p[0] <= s[0] and p[1] <= s[1];
            }
        }.f;
        const grows = to.scale >= from.scale;
        const shares = inside(if (grows) from.of(to.back().of(mid)) else to.of(from.back().of(mid)), size);
        const whole = 2.0 * std.math.pi;
        const turn = to.turn - from.turn;
        return .{
            .way = way,
            .size = size,
            .from = from,
            .turn = turn - whole * @round(turn / whole),
            .kind = if (way.seconds <= 0) .still else if (!shares) .aside else if (grows) .closer else .away,
        };
    }

    /// `next` after the motion `last`, which can be on. `came`: a picture of the view
    /// where `last` goes is there, so it is the old one of `next`. Without it the old
    /// picture stays the old one, and its map goes through both ways.
    pub fn after(last: ?Motion, came: bool, next: Way, size: [2]f64) Motion {
        const m = last orelse return .begin(next, .{}, size);
        if (came) return .begin(next, m.new().map, size);
        return .begin(.{ .map = m.way.map.then(next.map), .seconds = next.seconds }, m.old().map, size);
    }

    fn seconds(m: Motion) f64 {
        return if (m.kind == .still) still_seconds else m.way.seconds;
    }

    /// One picture on. `came`: a picture of the new view is there.
    pub fn tick(m: *Motion, dt: f64, came: bool) void {
        const d = @min(dt, longest);
        if (!came) {
            m.waited += dt;
            // Only a way closer shows something true without the new picture.
            if (m.kind != .closer) return;
        }
        m.at = @min(m.at + d, m.seconds());
        // On a way closer the new one comes in the middle third, so its edges are
        // nearly outside when a person can see them.
        if (came and (m.kind != .closer or m.at >= m.seconds() * part)) m.faded += d;
    }

    pub fn done(m: Motion) bool {
        return m.waited > patience or switch (m.kind) {
            .closer => m.at >= m.seconds() and m.fade() >= 1,
            else => m.at >= m.seconds(),
        };
    }

    /// How much of the fade is over, from 0 to 1
    fn fade(m: Motion) f64 {
        return @min(m.faded / (m.seconds() * if (m.kind == .closer or m.kind == .away) @as(f64, part) else 1), 1);
    }

    /// How far the motion is. Fast at first and soft at the end, as the glides of
    /// the core
    fn eased(m: Motion) f64 {
        const left = 1 - m.at / m.seconds();
        return 1 - left * left * left;
    }

    /// The old picture. It is on the new one, but on a way closer it is below.
    pub fn old(m: Motion) Layer {
        const e = m.eased();
        const opacity = if (m.kind == .closer) 1 else 1 - m.fade();
        switch (m.kind) {
            .still => return .{ .map = m.from, .opacity = opacity },
            .aside => {
                const mid = middle(m.size);
                const goal = m.from.of(m.way.map.back().of(mid));
                const dx = goal[0] - mid[0];
                const dy = goal[1] - mid[1];
                const n = step_aside * @min(m.size[0], m.size[1]) * e / @max(std.math.hypot(dx, dy), 1);
                var map = m.from;
                map.x -= dx * n;
                map.y -= dy * n;
                return .{ .map = map, .opacity = opacity };
            },
            .closer, .away => {
                const z = m.zooms();
                const lead = m.leads();
                return .{ .map = .through(m.from.scale * @exp2(z[0] * e), m.from.turn + m.turn * e, m.from.back().of(lead.from), lead.at(e)), .opacity = opacity };
            },
        }
    }

    /// The new picture
    pub fn new(m: Motion) Layer {
        if (m.kind == .still or m.kind == .aside) return .{ .map = .{}, .opacity = 1 };
        const e = m.eased();
        const z = m.zooms();
        const lead = m.leads();
        return .{ .map = .through(@exp2(-z[1] * (1 - e)), -m.turn * (1 - e), lead.to, lead.at(e)), .opacity = if (m.kind == .closer) m.fade() else 1 };
    }

    /// The zoom levels of the old picture and of the new one, below 0 for a way out
    fn zooms(m: Motion) [2]f64 {
        const all = std.math.log2(m.way.map.scale / m.from.scale);
        const n = @abs(all);
        const c = @min(n, coarse);
        const f = @min(n - c, fine);
        return if (m.kind == .closer) .{ c, f } else .{ -f, -c };
    }

    /// One place goes in a straight line, and is at one point in both pictures: the
    /// middle of the one with more detail.
    const Lead = struct {
        from: [2]f64,
        to: [2]f64,

        fn at(l: Lead, e: f64) [2]f64 {
            return .{ l.from[0] + (l.to[0] - l.from[0]) * e, l.from[1] + (l.to[1] - l.from[1]) * e };
        }
    };

    fn leads(m: Motion) Lead {
        const mid = middle(m.size);
        const to = m.way.map;
        if (m.kind == .closer) return .{ .from = m.from.of(to.back().of(mid)), .to = mid };
        return .{ .from = mid, .to = to.of(m.from.back().of(mid)) };
    }
};

// ---- Tests -------------------------------------------------------------------

const testing = std.testing;
const screen: [2]f64 = .{ 400, 800 };

fn near(want: Map, got: Map) !void {
    for ([_][2]f64{ .{ 0, 0 }, .{ 400, 0 }, .{ 0, 800 } }) |p| {
        const a = want.of(p);
        const b = got.of(p);
        try testing.expectApproxEqAbs(a[0], b[0], 1e-6);
        try testing.expectApproxEqAbs(a[1], b[1], 1e-6);
    }
}

test "a map and its way back, and two maps in a row" {
    const a: Map = .{ .scale = 3, .turn = 0.7, .x = 40, .y = -9 };
    const b: Map = .{ .scale = 0.25, .turn = -2, .x = 5, .y = 300 };
    try near(.{}, a.then(a.back()));
    const p: [2]f64 = .{ 17, 230 };
    const q = b.of(a.of(p));
    const r = a.then(b).of(p);
    try testing.expectApproxEqAbs(q[0], r[0], 1e-9);
    try testing.expectApproxEqAbs(q[1], r[1], 1e-9);
}

test "a long way is more than two levels or most of a screen" {
    try testing.expect(!long(.through(4, 0, .{ 200, 400 }, .{ 200, 400 }), screen));
    try testing.expect(long(.through(4.1, 0, .{ 200, 400 }, .{ 200, 400 }), screen));
    try testing.expect(long(.through(0.24, 0, .{ 200, 400 }, .{ 200, 400 }), screen));
    try testing.expect(!long(.{ .x = 590 }, screen));
    try testing.expect(long(.{ .x = 610 }, screen));
    try testing.expect(!long(.through(1, 3, .{ 200, 400 }, .{ 200, 400 }), screen));
}

/// Takes the whole way at 60 pictures a second, with the new picture there from
/// `late` on. No step of the old picture or of the new one is a jump.
fn walk(m: *Motion, late: usize) !usize {
    var n: usize = 0;
    var last = m.old();
    var last_new = m.new();
    while (!m.done()) : (n += 1) {
        if (n > 200) return error.NoEnd;
        m.tick(1.0 / 60.0, n >= late);
        const o = m.old();
        const w = m.new();
        for ([_]f64{ o.map.scale / last.map.scale, w.map.scale / last_new.map.scale }) |step| try testing.expect(@abs(std.math.log2(step)) < 0.25);
        // No picture is so large that one sign fills the screen.
        try testing.expect(o.map.scale <= 4 * @max(m.from.scale, 1) + 1e-9 and w.map.scale <= 4 + 1e-9);
        try testing.expect(@abs(o.opacity - last.opacity) < 0.13 and @abs(w.opacity - last_new.opacity) < 0.13);
        // Both show the place that leads at the same point.
        if (m.kind == .closer or m.kind == .away) {
            const lead = m.leads();
            const a = o.map.of(m.from.back().of(lead.from));
            const b = w.map.of(lead.to);
            try testing.expectApproxEqAbs(a[0], b[0], 1e-6);
            try testing.expectApproxEqAbs(a[1], b[1], 1e-6);
        }
        last = o;
        last_new = w;
    }
    return n;
}

test "closer: it begins with the old picture as it is, and ends with the new one as it is" {
    const way: Way = .{ .map = .through(45, 0.3, .{ 250, 300 }, .{ 200, 400 }), .seconds = 0.42 };
    var m: Motion = .begin(way, .{}, screen);
    try testing.expectEqual(.closer, m.kind);
    try near(.{}, m.old().map);
    try testing.expectEqual(0, m.new().opacity);
    const n = try walk(&m, 3);
    try testing.expect(n >= 25 and n <= 28);
    try near(.{}, m.new().map);
    try testing.expectEqual(1, m.new().opacity);
}

test "closer with a late picture: the old one goes to the end and waits there" {
    const way: Way = .{ .map = .through(45, 0, .{ 250, 300 }, .{ 200, 400 }), .seconds = 0.42 };
    var m: Motion = .begin(way, .{}, screen);
    for (0..30) |_| m.tick(1.0 / 60.0, false);
    try near(.through(4, 0, .{ 250, 300 }, .{ 200, 400 }), m.old().map);
    try testing.expectEqual(0, m.new().opacity);
    try testing.expect(!m.done());
    _ = try walk(&m, 0);
    try testing.expectEqual(1, m.new().opacity);
}

test "away: nothing moves before the new picture is there, and it fills the screen all the time" {
    const way: Way = .{ .map = .through(1.0 / 45.0, 0, .{ 200, 400 }, .{ 150, 500 }), .seconds = 0.42 };
    var m: Motion = .begin(way, .{}, screen);
    try testing.expectEqual(.away, m.kind);
    for (0..10) |_| m.tick(1.0 / 60.0, false);
    try near(.{}, m.old().map);
    while (!m.done()) {
        const w = m.new().map;
        const a = w.of(.{ 0, 0 });
        const b = w.of(screen);
        try testing.expect(a[0] <= 1e-6 and a[1] <= 1e-6 and b[0] >= screen[0] - 1e-6 and b[1] >= screen[1] - 1e-6);
        m.tick(1.0 / 60.0, true);
    }
    try near(.{}, m.new().map);
    try testing.expectEqual(0, m.old().opacity);
}

test "aside: with no ground in common the old picture leaves by a small step" {
    var m: Motion = .begin(.{ .map = .{ .x = -5000 }, .seconds = 0.42 }, .{}, screen);
    try testing.expectEqual(.aside, m.kind);
    _ = try walk(&m, 2);
    try near(.{ .x = -40 }, m.old().map);
    try testing.expectEqual(0, m.old().opacity);
}

test "less motion: only a fade" {
    var m: Motion = .begin(.{ .map = .through(45, 0, .{ 200, 400 }, .{ 200, 400 }), .seconds = 0 }, .{}, screen);
    try testing.expectEqual(.still, m.kind);
    while (!m.done()) {
        m.tick(1.0 / 60.0, true);
        try near(.{}, m.old().map);
        try near(.{}, m.new().map);
    }
}

test "no new picture ends the way" {
    var m: Motion = .begin(.{ .map = .{ .x = -5000 }, .seconds = 0.42 }, .{}, screen);
    var n: usize = 0;
    while (!m.done()) : (n += 1) m.tick(1.0 / 60.0, false);
    try testing.expect(n >= 47 and n <= 50);
}

test "a second way on the way begins where the picture is" {
    const first: Way = .{ .map = .through(45, 0, .{ 250, 300 }, .{ 200, 400 }), .seconds = 0.42 };
    const home: Way = .{ .map = first.map.back(), .seconds = 0.42 };
    for ([_]bool{ false, true }) |came| {
        var m: Motion = .after(null, false, first, screen);
        for (0..8) |_| m.tick(1.0 / 60.0, came);
        // The picture that a person sees, and that the next way keeps as its old one
        const now = if (came) m.new().map else m.old().map;
        var second: Motion = .after(m, came, home, screen);
        try near(now, second.old().map);
        // With no picture of the first way, home is the view of the old picture.
        if (!came) try near(.{}, second.way.map);
        _ = try walk(&second, 0);
        try near(.{}, second.new().map);
    }
}
