//! The places of the view whose chart is not drawn yet: gray ground with thin lines.
//!
//! Without this such a place has the color of water, or the coarse land of the world map.
//! The lines are there from the first frame. The words come after a second, one time for
//! each place that hangs together. A chart that fails keeps the lines and has other words.
//!
//! The lines stand still on the screen while the chart moves below them, so the geometry is
//! made again for each frame that has such a place. There are few, and only for a moment.

const std = @import("std");
const camera = @import("charttable").camera;
const overlay = @import("overlay.zig");
const waiting = @import("waiting.zig");

/// A box in fractions of the world. The x of one in the view can be below 0 or above 1.
pub const Rect = struct {
    x0: f64,
    y0: f64,
    x1: f64,
    y1: f64,

    pub fn and_(a: Rect, b: Rect) ?Rect {
        const r: Rect = .{ .x0 = @max(a.x0, b.x0), .y0 = @max(a.y0, b.y0), .x1 = @min(a.x1, b.x1), .y1 = @min(a.y1, b.y1) };
        return if (r.x1 > r.x0 and r.y1 > r.y0) r else null;
    }

    fn holds(a: Rect, b: Rect) bool {
        return a.x0 <= b.x0 and a.y0 <= b.y0 and a.x1 >= b.x1 and a.y1 >= b.y1;
    }

    fn around(a: Rect, b: Rect) Rect {
        return .{ .x0 = @min(a.x0, b.x0), .y0 = @min(a.y0, b.y0), .x1 = @max(a.x1, b.x1), .y1 = @max(a.y1, b.y1) };
    }

    fn touches(a: Rect, b: Rect) bool {
        return a.x0 <= b.x1 + eps and b.x0 <= a.x1 + eps and a.y0 <= b.y1 + eps and b.y0 <= a.y1 + eps;
    }

    fn area(a: Rect) f64 {
        return (a.x1 - a.x0) * (a.y1 - a.y0);
    }
};

/// Two tiles have one edge, and each computes it. A millimeter on the earth is 2.5e-11.
const eps = 1e-12;

/// A chart that is open, with the first level that has it.
pub const Chart = struct {
    box: Rect,
    min_zoom: u8,

    pub fn of(west: f64, south: f64, east: f64, north: f64, min_zoom: u8) Chart {
        return .{ .min_zoom = min_zoom, .box = .{
            .x0 = (west + 180) / 360,
            .x1 = (east + 180) / 360,
            .y0 = camera.lonLatToWorld(0, @min(north, 85)).y,
            .y1 = camera.lonLatToWorld(0, @max(south, -85)).y,
        } };
    }
};

/// A tile that the picture on the screen was made for.
pub const Tile = struct { z: u8, x: u32, y: u32, state: enum { drawn, loading, failed } };

pub const Place = struct { rect: Rect, failed: bool = false };

/// More places than this are one place.
const places_max = 256;
/// More charts than this in one tile, and their common box has the lines.
const parts_max = 8;

/// The places of the view with no chart, though one belongs there. `tiles` has each tile
/// of the picture on the screen, and `level` is the level of the next one. `gone` has the
/// charts that failed while they were drawn, and that are not in `charts` any more.
pub fn places(a: std.mem.Allocator, out: *std.ArrayList(Place), cam: camera.Camera, tiles: []const Tile, charts: []const Chart, gone: []const Chart, level: u8) !void {
    const he = cam.halfExtents();
    const view: Rect = .{ .x0 = cam.center.x - he.x, .x1 = cam.center.x + he.x, .y0 = cam.center.y - he.y, .y1 = cam.center.y + he.y };
    // The tiles are full rows, so the rows and the columns can be looked at apart.
    var top = std.math.inf(f64);
    var bottom = -std.math.inf(f64);
    var whole = true;
    for (tiles) |one| {
        const r = placeOf(one);
        top = @min(top, r.y0);
        bottom = @max(bottom, r.y1);
        whole = whole and one.state == .drawn;
    }
    const high = top <= view.y0 and bottom >= view.y1;
    if (whole and high and gone.len == 0 and nextGap(tiles, view.x0, view.x1) == null) return; // nearly each frame

    var close: std.ArrayList(Chart) = .empty;
    defer close.deinit(a);
    for (charts) |c| {
        var copies: Copies = .of(c.box, view);
        while (copies.next()) |b| try close.append(a, .{ .box = b, .min_zoom = c.min_zoom });
    }
    for (gone) |g| {
        if (g.min_zoom > level) continue;
        var copies: Copies = .of(g.box, view);
        while (copies.next()) |b| try without(a, out, b, close.items, level);
    }
    if (close.items.len == 0) return;

    for (tiles) |one| if (one.state != .drawn) {
        var copies: Copies = .of(placeOf(one), view);
        while (copies.next()) |b| try add(a, out, b, close.items, one.z, one.state == .failed);
    };
    const y0 = std.math.clamp(top, view.y0, view.y1);
    const y1 = std.math.clamp(bottom, y0, view.y1);
    for ([_][2]f64{ .{ view.y0, y0 }, .{ y1, view.y1 } }) |y| {
        if (y[1] > y[0]) try add(a, out, .{ .x0 = view.x0, .x1 = view.x1, .y0 = y[0], .y1 = y[1] }, close.items, level, false);
    }
    if (y1 <= y0) return;
    var x = view.x0;
    while (nextGap(tiles, x, view.x1)) |gap| : (x = gap[1]) {
        try add(a, out, .{ .x0 = gap[0], .x1 = gap[1], .y0 = y0, .y1 = y1 }, close.items, level, false);
    }
}

/// The parts of a box in the view, one for each copy of the world.
const Copies = struct {
    box: Rect,
    view: Rect,
    d: f64,

    fn of(box: Rect, view: Rect) Copies {
        return .{ .box = box, .view = view, .d = @floor(view.x0 - box.x1) };
    }

    fn next(self: *Copies) ?Rect {
        while (self.box.x0 + self.d < self.view.x1) {
            const b: Rect = .{ .x0 = self.box.x0 + self.d, .y0 = self.box.y0, .x1 = self.box.x1 + self.d, .y1 = self.box.y1 };
            self.d += 1;
            if (b.and_(self.view)) |r| return r;
        }
        return null;
    }
};

/// The first columns between `from` and `to` that no tile has. The tiles go on round the
/// world, so what counts is each column, and not the box around them.
fn nextGap(tiles: []const Tile, from: f64, to: f64) ?[2]f64 {
    var x = from;
    while (x < to - eps) {
        var end = x; // of the tiles that begin before x
        var start = to; // of the first one that begins after it
        for (tiles) |one| {
            const r = placeOf(one);
            const d = @floor(x - r.x0 + eps);
            if (r.x1 + d > x + eps) end = @max(end, r.x1 + d) else start = @min(start, r.x0 + d + 1);
        }
        if (end == x) return .{ x, start };
        x = end;
    }
    return null;
}

/// The parts of a chart that failed where no other chart is. A wider chart shows by itself.
fn without(a: std.mem.Allocator, out: *std.ArrayList(Place), box: Rect, charts: []const Chart, level: u8) !void {
    const from = out.items.len;
    try out.append(a, .{ .rect = box, .failed = true });
    for (charts) |c| {
        if (c.min_zoom > level) continue;
        var i = from;
        while (i < out.items.len) {
            const r = out.items[i].rect;
            const x = c.box.and_(r) orelse {
                i += 1;
                continue;
            };
            _ = out.swapRemove(i);
            // What is left comes at the end, and the same chart cuts nothing off it.
            for ([_]Rect{
                .{ .x0 = r.x0, .x1 = r.x1, .y0 = r.y0, .y1 = x.y0 },
                .{ .x0 = r.x0, .x1 = r.x1, .y0 = x.y1, .y1 = r.y1 },
                .{ .x0 = r.x0, .x1 = x.x0, .y0 = x.y0, .y1 = x.y1 },
                .{ .x0 = x.x1, .x1 = r.x1, .y0 = x.y0, .y1 = x.y1 },
            }) |p| if (p.x1 > p.x0 and p.y1 > p.y0 and out.items.len < places_max) try out.append(a, .{ .rect = p, .failed = true });
        }
    }
}

fn placeOf(tile: Tile) Rect {
    const n = std.math.exp2(@as(f64, @floatFromInt(tile.z)));
    const x: f64 = @floatFromInt(tile.x);
    const y: f64 = @floatFromInt(tile.y);
    return .{ .x0 = x / n, .y0 = y / n, .x1 = (x + 1) / n, .y1 = (y + 1) / n };
}

/// True when one of the boxes touches the tile. Words and symbols of a chart reach past
/// its edge, so a tile beside the box counts too.
pub fn near(tile: Tile, boxes: []const Rect) bool {
    const r = placeOf(tile);
    const edge = (r.x1 - r.x0) / 4;
    for (boxes) |b| {
        const wide: Rect = .{ .x0 = b.x0 - edge, .y0 = b.y0 - edge, .x1 = b.x1 + edge, .y1 = b.y1 + edge };
        // A box over the date line has its end past 1, or its start below 0.
        for ([_]f64{ -1, 0, 1 }) |d| {
            if (wide.and_(.{ .x0 = r.x0 + d, .y0 = r.y0, .x1 = r.x1 + d, .y1 = r.y1 }) != null) return true;
        }
    }
    return false;
}

/// The parts of `r` that a chart of this level has.
fn add(a: std.mem.Allocator, out: *std.ArrayList(Place), r: Rect, charts: []const Chart, level: u8, failed: bool) !void {
    var parts: [parts_max]Rect = undefined;
    var n: usize = 0;
    var all: ?Rect = null;
    for (charts) |c| {
        if (c.min_zoom > level) continue;
        const p = c.box.and_(r) orelse continue;
        all = if (all) |x| x.around(p) else p;
        const inside = for (parts[0..@min(n, parts_max)]) |q| {
            if (q.holds(p)) break true;
        } else false;
        if (inside) continue;
        if (n < parts_max) parts[n] = p;
        n += 1;
    }
    const whole = all orelse return;
    if (n > parts_max) {
        parts[0] = whole;
        n = 1;
    }
    for (parts[0..n]) |p| {
        if (out.items.len >= places_max) return;
        try out.append(a, .{ .rect = p, .failed = failed });
    }
}

// ---- the lines --------------------------------------------------------------

/// From one line to the next, and the width of one, in points.
const line_step = 11.0;
const line_width = 1.5;

pub const Inks = struct {
    ground: [4]f32,
    line: [4]f32,

    pub fn of(scheme: overlay.Scheme) Inks {
        return switch (scheme) {
            .day => .{ .ground = rgb(0xdfe2e5), .line = rgb(0x8b959e) },
            .dusk => .{ .ground = rgb(0x3a4046), .line = rgb(0x6b757e) },
            .night => .{ .ground = rgb(0x12181d), .line = rgb(0x3a444c) },
        };
    }

    fn rgb(c: u24) [4]f32 {
        const f = struct {
            fn of(v: u24) f32 {
                return @as(f32, @floatFromInt(v & 0xff)) / 255;
            }
        }.of;
        return .{ f(c >> 16), f(c >> 8), f(c), 1 };
    }
};

/// The ground and the lines, from the middle of the view.
pub fn draw(a: std.mem.Allocator, out: *std.ArrayList(overlay.Vertex), list: []const Place, cam: camera.Camera, inks: Inks) !void {
    for (list) |p| try fan(a, out, &corners(p.rect, cam), inks.ground);
    for (list) |p| {
        const quad = corners(p.rect, cam);
        var lo = std.math.inf(f64);
        var hi = -std.math.inf(f64);
        for (quad) |q| {
            lo = @min(lo, way(q, cam));
            hi = @max(hi, way(q, cam));
        }
        var k = @floor((lo - line_width) / line_step);
        while (k * line_step < hi) : (k += 1) {
            var one: [8]camera.Vec2 = undefined;
            var two: [8]camera.Vec2 = undefined;
            const upper = cut(&quad, &one, cam, k * line_step, 1);
            try fan(a, out, cut(upper, &two, cam, k * line_step + line_width, -1), inks.line);
        }
    }
}

fn corners(r: Rect, cam: camera.Camera) [4]camera.Vec2 {
    const x0 = r.x0 - cam.center.x;
    const x1 = r.x1 - cam.center.x;
    const y0 = r.y0 - cam.center.y;
    const y1 = r.y1 - cam.center.y;
    return .{ .{ .x = x0, .y = y0 }, .{ .x = x1, .y = y0 }, .{ .x = x1, .y = y1 }, .{ .x = x0, .y = y1 } };
}

/// A point of the world on the screen, in points from its upper left corner.
fn onScreen(p: camera.Vec2, cam: camera.Camera) camera.Vec2 {
    const s = cam.worldToPx();
    const c = @cos(cam.rotation);
    const n = @sin(cam.rotation);
    return .{ .x = (c * p.x - n * p.y) * s + cam.vw / 2, .y = (n * p.x + c * p.y) * s + cam.vh / 2 };
}

/// How far a point lies across the lines, in points of the screen.
fn way(p: camera.Vec2, cam: camera.Camera) f64 {
    const q = onScreen(p, cam);
    return (q.x + q.y) * std.math.sqrt1_2;
}

/// The part of a shape with no hollow on one side of a line: above `at` for `side` 1, and
/// below it for -1.
fn cut(shape: []const camera.Vec2, out: *[8]camera.Vec2, cam: camera.Camera, at: f64, side: f64) []const camera.Vec2 {
    var n: usize = 0;
    for (shape, 0..) |p, i| {
        const q = shape[(i + 1) % shape.len];
        const dp = (way(p, cam) - at) * side;
        const dq = (way(q, cam) - at) * side;
        if (dp >= 0) {
            out[n] = p;
            n += 1;
        }
        if ((dp >= 0) != (dq >= 0)) {
            const t = dp / (dp - dq);
            out[n] = .{ .x = p.x + (q.x - p.x) * t, .y = p.y + (q.y - p.y) * t };
            n += 1;
        }
    }
    return out[0..n];
}

fn fan(a: std.mem.Allocator, out: *std.ArrayList(overlay.Vertex), shape: []const camera.Vec2, c: [4]f32) !void {
    if (shape.len < 3) return;
    for (1..shape.len - 1) |i| for ([_]usize{ 0, i, i + 1 }) |k| {
        try out.append(a, .{ .x = @floatCast(shape[k].x), .y = @floatCast(shape[k].y), .r = c[0], .g = c[1], .b = c[2], .a = c[3] });
    };
}

// ---- the words --------------------------------------------------------------

/// So long a place has only its lines.
pub const words_after_ms = 1000;

/// When to ask for the failed places of a chart that works again. The first time is at
/// once. A file with one bad spot works and fails in turn, so each next time waits twice
/// as long, or the chart would be drawn again and again.
pub const Again = struct {
    due: bool = false,
    last: ?i64 = null,
    wait: i64 = first,

    const first = 10_000;
    const most = 600_000;

    /// True one time for each `due` that has waited long enough.
    pub fn take(self: *Again, now: i64) bool {
        if (!self.due) return false;
        if (self.last) |last| {
            const past = now - last;
            if (past < self.wait) return false;
            // A long time with no trouble: the next one is a new trouble.
            self.wait = if (past > 2 * most) first else @min(2 * self.wait, most);
        }
        self.due = false;
        self.last = now;
        return true;
    }

    /// How long until `take` can be true, or null with nothing due.
    pub fn dueIn(self: *const Again, now: i64) ?i64 {
        if (!self.due) return null;
        return @max(0, self.wait - (now - (self.last orelse return 0)));
    }
};
const words_max = 6;
const half_h = 17.0;

pub const Words = struct {
    pub const Said = struct {
        failed: bool,
        at: camera.Vec2,
        /// How large the place was, as a part of the world.
        room: f64 = 0,
    };

    said: [words_max]Said = undefined,
    n: usize = 0,
    since_ms: ?i64 = null,

    fn text(bad: bool) []const u8 {
        return if (bad) "This chart did not open" else "Drawing the chart...";
    }

    /// True when the words about a chart that failed are on the screen.
    pub fn failed(w: *const Words) bool {
        for (w.said[0..w.n]) |s| if (s.failed) return true;
        return false;
    }

    /// Half the width of the plate.
    fn half(bad: bool) f64 {
        return if (bad) 101 else 83;
    }

    /// Finds the words for these places. True when they are not those of before. Words that
    /// still have their place stay where they are.
    pub fn step(w: *Words, a: std.mem.Allocator, list: []const Place, cam: camera.Camera, now_ms: i64) !bool {
        if (list.len == 0) {
            const had = w.n > 0;
            w.* = .{};
            return had;
        }
        const since = w.since_ms orelse now_ms;
        w.since_ms = since;
        const late = now_ms - since >= words_after_ms;

        var old = w.*;
        w.n = 0;
        const group = try a.alloc(usize, list.len);
        defer a.free(group);
        const rects = try a.alloc(Place, list.len);
        defer a.free(rects);
        @memcpy(rects, list);
        const joined = rects[0..join(rects)];
        groups(joined, group[0..joined.len]);

        for (joined, 0..) |p, g| {
            if (group[g] != g or (!late and !p.failed) or w.n == words_max) continue;
            var room: f64 = 0;
            for (joined, group[0..joined.len]) |q, of| {
                if (of == g) room += q.rect.area();
            }
            // The words of before, when they stand in this place. One that has grown, as when
            // tiles fail one after the other, has them in the middle again.
            const kept = for (old.said[0..old.n]) |s| {
                if (s.failed == p.failed and room < 1.25 * s.room and fits(s.at, joined, group[0..joined.len], g, cam)) break s;
            } else null;
            const next: Said = kept orelse new: {
                const middle: camera.Vec2 = .{ .x = cam.center.x, .y = cam.center.y };
                if (fits(middle, joined, group[0..joined.len], g, cam)) break :new .{ .failed = p.failed, .at = middle, .room = room };
                var best: ?usize = null;
                for (joined, group[0..joined.len], 0..) |q, of, i| {
                    if (of == g and (best == null or q.rect.area() > joined[best.?].rect.area())) best = i;
                }
                const r = joined[best.?].rect;
                const mid: camera.Vec2 = .{ .x = (r.x0 + r.x1) / 2, .y = (r.y0 + r.y1) / 2 };
                if (!fits(mid, joined, group[0..joined.len], g, cam)) continue;
                break :new .{ .failed = p.failed, .at = mid, .room = room };
            };
            w.said[w.n] = next;
            w.n += 1;
        }
        if (w.n != old.n) return true;
        for (w.said[0..w.n], old.said[0..old.n]) |x, y| if (!std.meta.eql(x, y)) return true;
        return false;
    }

    /// True when the plate with its middle at `at` lies in the view, and in one place.
    fn fits(at: camera.Vec2, list: []const Place, group: []const usize, g: usize, cam: camera.Camera) bool {
        const mid = onScreen(.{ .x = at.x - cam.center.x, .y = at.y - cam.center.y }, cam);
        const hw = half(list[g].failed) + 6;
        const hh = half_h + 6;
        for ([_][2]f64{ .{ 0, 0 }, .{ -1, -1 }, .{ 1, -1 }, .{ 1, 1 }, .{ -1, 1 } }) |c| {
            const x = mid.x + c[0] * hw;
            const y = mid.y + c[1] * hh;
            if (x < 0 or y < 0 or x > cam.vw or y > cam.vh) return false;
            // Back to the world, with no jump at the line of the date.
            const s = cam.worldToPx();
            const ex = x - cam.vw / 2;
            const ey = y - cam.vh / 2;
            const cs = @cos(cam.rotation);
            const sn = @sin(cam.rotation);
            const wx = cam.center.x + (cs * ex + sn * ey) / s;
            const wy = cam.center.y + (-sn * ex + cs * ey) / s;
            const in = for (list, group) |p, of| {
                if (of == g and wx >= p.rect.x0 - eps and wx <= p.rect.x1 + eps and wy >= p.rect.y0 - eps and wy <= p.rect.y1 + eps) break true;
            } else false;
            if (!in) return false;
        }
        return true;
    }

    /// A batch for the overlay.
    pub fn write(w: *const Words, a: std.mem.Allocator, json: *std.ArrayList(u8), inks: waiting.Inks, ink: [4]f64) !void {
        try json.appendSlice(a, "{\"set\":[");
        for (w.said[0..w.n], 0..) |s, i| {
            const ll = camera.worldToLonLat(s.at);
            try json.print(a, "{s}{{\"id\":\"{d}\",\"kind\":\"canvas\",\"space\":\"points\",\"at\":[{d},{d}],\"cmds\":[[\"sa\"],[\"ta\",\"center\"]", .{ if (i > 0) "," else "", i, ll.x, ll.y });
            var with = inks;
            with.better = if (s.failed) inks.ink else ink;
            with.edge = if (s.failed) inks.ink else ink;
            with.edge[3] = 0.25;
            try waiting.plateOf(a, json, text(s.failed), .{ .w = half(s.failed), .h = half_h }, 15, .{ .x = 0, .y = 0 }, with);
            try json.appendSlice(a, "]}");
        }
        try json.appendSlice(a, "]}");
    }
};

/// Makes one of two places that have a whole side in common. Returns how many are left.
fn join(list: []Place) usize {
    var n = list.len;
    var again = true;
    while (again) {
        again = false;
        var i: usize = 0;
        while (i < n) : (i += 1) {
            var k = i + 1;
            while (k < n) {
                const p = list[i].rect;
                const q = list[k].rect;
                const beside = same(p.y0, q.y0) and same(p.y1, q.y1) or same(p.x0, q.x0) and same(p.x1, q.x1);
                if (list[i].failed == list[k].failed and p.touches(q) and (beside or p.holds(q) or q.holds(p))) {
                    list[i].rect = p.around(q);
                    n -= 1;
                    list[k] = list[n];
                    again = true;
                } else k += 1;
            }
        }
    }
    return n;
}

fn same(a: f64, b: f64) bool {
    return @abs(a - b) <= eps;
}

/// Gives each place the number of the first one that it hangs together with.
fn groups(list: []const Place, out: []usize) void {
    for (out, 0..) |*g, i| g.* = i;
    var again = true;
    while (again) {
        again = false;
        for (list, 0..) |p, i| for (list[0..i], 0..) |q, k| {
            if (out[i] == out[k] or p.failed != q.failed or !p.rect.touches(q.rect)) continue;
            const least = @min(out[i], out[k]);
            out[i] = least;
            out[k] = least;
            again = true;
        };
    }
}

// ---- tests ------------------------------------------------------------------

const testing = std.testing;

/// A view of 512 x 512 points at zoom 10, with one corner of four tiles in its middle.
fn look() camera.Camera {
    const mid: camera.Vec2 = .{ .x = 300.0 / 1024.0, .y = 400.0 / 1024.0 };
    return .{ .origin = mid, .center = mid, .zoom = 10, .vw = 512, .vh = 512 };
}

fn tileOf(x: u32, y: u32, state: @FieldType(Tile, "state")) Tile {
    return .{ .z = 10, .x = x, .y = y, .state = state };
}

const everywhere: Chart = .{ .box = .{ .x0 = 0.2, .y0 = 0.2, .x1 = 0.8, .y1 = 0.8 }, .min_zoom = 7 };

/// The share of the view that has no chart yet.
fn share(cam: camera.Camera, tiles: []const Tile, charts: []const Chart) !f64 {
    var out: std.ArrayList(Place) = .empty;
    defer out.deinit(testing.allocator);
    try places(testing.allocator, &out, cam, tiles, charts, &.{}, 10);
    var sum: f64 = 0;
    for (out.items) |p| sum += p.rect.area();
    const he = cam.halfExtents();
    return sum / (4 * he.x * he.y);
}

test "a tile that is on its way has the lines, and only where a chart is" {
    const four = [_]Tile{ tileOf(299, 399, .drawn), tileOf(300, 399, .loading), tileOf(299, 400, .drawn), tileOf(300, 400, .drawn) };
    try testing.expectApproxEqAbs(0.25, try share(look(), &four, &.{everywhere}), 1e-9);
    try testing.expectEqual(0, try share(look(), &four, &.{}));
    // A chart that begins at a closer level is not in this picture.
    try testing.expectEqual(0, try share(look(), &four, &.{.{ .box = everywhere.box, .min_zoom = 11 }}));
    // One that ends in the middle of the tile
    const part: Chart = .{ .box = .{ .x0 = 0.2, .y0 = 0.2, .x1 = 300.25 / 1024.0, .y1 = 0.8 }, .min_zoom = 7 };
    try testing.expectApproxEqAbs(0.125, try share(look(), &four, &.{part}), 1e-9);
}

test "the room round the picture has the lines, and no picture has them everywhere" {
    const cam = look();
    try testing.expectApproxEqAbs(1, try share(cam, &.{}, &.{everywhere}), 1e-9);
    const four = [_]Tile{ tileOf(299, 399, .drawn), tileOf(300, 399, .drawn), tileOf(299, 400, .drawn), tileOf(300, 400, .drawn) };
    try testing.expectEqual(0, try share(cam, &four, &.{everywhere}));
    var wide = cam;
    wide.zoom = 8; // the picture has a quarter of it
    try testing.expectApproxEqAbs(0.75, try share(wide, &four, &.{everywhere}), 1e-9);
    var aside = cam;
    aside.center.x += 0.25 / 1024.0;
    try testing.expectApproxEqAbs(0, try share(aside, &four, &.{everywhere}), 1e-9);
    aside.center.x += 0.5 / 1024.0;
    try testing.expectApproxEqAbs(0.25, try share(aside, &four, &.{everywhere}), 1e-9);
}

test "a picture of half the world has a side in the north and in the south" {
    var cam = look();
    cam.vw = 1280;
    cam.vh = 640;
    cam.zoom = 3;
    cam.center = .{ .x = 0.25, .y = 0.375 };
    var half: [8]Tile = undefined;
    for (&half, 0..) |*t, i| t.* = .{ .z = 3, .x = @intCast(i % 4), .y = @intCast(2 + i / 4), .state = .drawn };
    const all: Chart = .of(-180, -85, 180, 85, 0);
    try testing.expectEqual(0, try share(cam, &half, &.{all}));
    for ([_]f64{ -1, 1 }) |side_| {
        var on = cam;
        on.center.y += side_ * 320.0 / 4096.0;
        try testing.expectApproxEqAbs(0.2, try share(on, &half, &.{all}), 1e-9);
    }
    // One that goes round the world has none in the west and in the east, and still those.
    var round: [16]Tile = undefined;
    for (&round, 0..) |*t, i| t.* = .{ .z = 3, .x = @intCast(i % 8), .y = @intCast(2 + i / 8), .state = .drawn };
    cam.center.x = 0.9;
    try testing.expectEqual(0, try share(cam, &round, &.{all}));
    cam.center.y -= 320.0 / 4096.0;
    try testing.expectApproxEqAbs(0.2, try share(cam, &round, &.{all}), 1e-9);
}

test "after a jump round the world, each column that the old picture lacks has the lines" {
    var cam = look();
    cam.vw = 1280;
    cam.vh = 640;
    cam.zoom = 3;
    cam.center.y = 0.375;
    const all: Chart = .of(-180, -85, 180, 85, 0);
    var buf: [16]Tile = undefined;
    for (0..8) |first| for (1..9) |columns| for (0..64) |to| {
        for (buf[0 .. 2 * columns], 0..) |*t, i| t.* = .{ .z = 3, .x = @intCast((first + i / 2) % 8), .y = @intCast(2 + i % 2), .state = .drawn };
        cam.center.x = @as(f64, @floatFromInt(to)) / 64;
        // Each 64th of the world is in the picture or not, and the view has 20 of them.
        var lacks: f64 = 0;
        for (0..20) |k| {
            const column = ((to + 64 - 10 + k) % 64) / 8;
            if ((column + 8 - first) % 8 >= columns) lacks += 1;
        }
        try testing.expectApproxEqAbs(lacks / 20, try share(cam, buf[0 .. 2 * columns], &.{all}), 1e-9);
    };
}

test "a view wider than the world has the lines in each copy" {
    var cam = look();
    cam.vw = 1280;
    cam.vh = 512;
    cam.zoom = 1; // 1.25 worlds
    cam.center = .{ .x = 0.5, .y = 0.5 };
    const all: Chart = .of(-180, -85, 180, 85, 0);
    const two = [_]Tile{ .{ .z = 1, .x = 0, .y = 0, .state = .loading }, .{ .z = 1, .x = 1, .y = 0, .state = .drawn }, .{ .z = 1, .x = 0, .y = 1, .state = .loading }, .{ .z = 1, .x = 1, .y = 1, .state = .drawn } };
    try testing.expectApproxEqAbs(0.625 / 1.25, try share(cam, &two, &.{all}), 1e-9);
    try testing.expectApproxEqAbs(1, try share(cam, &.{}, &.{all}), 1e-9);
}

test "a chart that failed and left has the lines where no other chart is" {
    const cam = look();
    const four = [_]Tile{ tileOf(299, 399, .drawn), tileOf(300, 399, .drawn), tileOf(299, 400, .drawn), tileOf(300, 400, .drawn) };
    var left = everywhere;
    left.box.x1 = cam.center.x;
    const upper: Chart = .{ .box = .{ .x0 = 0.2, .x1 = 0.8, .y0 = 0.2, .y1 = cam.center.y }, .min_zoom = 7 };
    for ([_][]const Chart{ &.{}, &.{left}, &.{ left, upper }, &.{everywhere} }, [_]f64{ 1, 0.5, 0.25, 0 }) |charts, want| {
        var out: std.ArrayList(Place) = .empty;
        defer out.deinit(testing.allocator);
        try places(testing.allocator, &out, cam, &four, charts, &.{everywhere}, 10);
        var sum: f64 = 0;
        for (out.items) |p| {
            try testing.expect(p.failed);
            sum += p.rect.area();
        }
        const he = cam.halfExtents();
        try testing.expectApproxEqAbs(want, sum / (4 * he.x * he.y), 1e-9);
    }
}

test "the line of the date does not part a place" {
    var cam = look();
    cam.center.x = 0.0001;
    const chart: Chart = .of(179, 30, 181, 50, 0);
    try testing.expectApproxEqAbs(1, try share(cam, &.{}, &.{chart}), 1e-9);
    const one = [_]Tile{ tileOf(1023, 399, .loading), tileOf(0, 399, .drawn), tileOf(1023, 400, .drawn), tileOf(0, 400, .drawn) };
    try testing.expect(try share(cam, &one, &.{chart}) > 0.1);
}

test "the lines stand still while the chart moves, and stay in their place" {
    var cam = look();
    cam.rotation = 0.4;
    const list = [_]Place{.{ .rect = .{ .x0 = cam.center.x, .y0 = cam.center.y, .x1 = cam.center.x + 0.3 / 1024.0, .y1 = cam.center.y + 0.2 / 1024.0 } }};
    for (0..2) |i| {
        cam.center.x += @as(f64, @floatFromInt(i)) * 0.0137 / 1024.0;
        var out: std.ArrayList(overlay.Vertex) = .empty;
        defer out.deinit(testing.allocator);
        const inks: Inks = .of(.day);
        try draw(testing.allocator, &out, &list, cam, inks);
        try testing.expect(out.items.len > 6 and out.items.len % 3 == 0);
        for (out.items, 0..) |v, n| {
            const wx = v.x + cam.center.x;
            const wy = v.y + cam.center.y;
            const r = list[0].rect;
            try testing.expect(wx > r.x0 - 1e-9 and wx < r.x1 + 1e-9 and wy > r.y0 - 1e-9 and wy < r.y1 + 1e-9);
            if (n < 6) continue;
            try testing.expectEqual(inks.line[0], v.r);
            const d = @mod(way(.{ .x = v.x, .y = v.y }, cam) + 0.01, line_step);
            try testing.expect(d < line_width + 0.02);
        }
    }
}

test "a chart that works again is asked for at once, and then with a longer wait each time" {
    var again: Again = .{};
    try std.testing.expect(!again.take(0));
    again.due = true;
    try std.testing.expectEqual(@as(?i64, 0), again.dueIn(5));
    try std.testing.expect(again.take(5) and !again.take(6));
    try std.testing.expectEqual(@as(?i64, null), again.dueIn(6));
    again.due = true;
    try std.testing.expectEqual(@as(?i64, 9_999), again.dueIn(6));
    // A file with one bad spot: it is due in each step.
    var times: u32 = 0;
    var now: i64 = 6;
    while (now < 3_600_000) : (now += 100) {
        again.due = true;
        if (again.take(now)) times += 1;
    }
    try std.testing.expect(times >= 6 and times <= 12);
    // After a quiet time the first wait is short again.
    again.due = true;
    try std.testing.expect(again.take(now + 3_600_000));
    again.due = true;
    try std.testing.expect(!again.take(now + 3_605_000) and again.take(now + 3_610_000));
}

test "the words come after a second, one time for a place, and stay where they are" {
    var cam = look();
    const e: f64 = 1.0 / 1024.0;
    const x = cam.center.x;
    const y = cam.center.y;
    // Two tiles side by side: 512 x 256 points
    const row = [_]Place{
        .{ .rect = .{ .x0 = x - e / 2, .y0 = y - e / 2, .x1 = x, .y1 = y } },
        .{ .rect = .{ .x0 = x, .y0 = y - e / 2, .x1 = x + e / 2, .y1 = y } },
    };
    var w: Words = .{};
    try testing.expect(!try w.step(testing.allocator, &row, cam, 5000));
    try testing.expect(!try w.step(testing.allocator, &row, cam, 5999));
    try testing.expect(try w.step(testing.allocator, &row, cam, 6000));
    try testing.expectEqual(1, w.n);
    try testing.expectApproxEqAbs(x, w.said[0].at.x, 1e-9);
    // One tile landed: the place is too narrow for the words, and then there is none.
    cam.center.x += 0.01 * e;
    try testing.expect(!try w.step(testing.allocator, &row, cam, 6010));
    try testing.expect(try w.step(testing.allocator, row[1..], cam, 6020));
    try testing.expectEqual(1, w.n);
    try testing.expect(w.said[0].at.x > x);
    try testing.expect(try w.step(testing.allocator, &.{}, cam, 6030));
    try testing.expect(!try w.step(testing.allocator, &row, cam, 6040));
    // A chart that failed says so at once.
    var bad = row;
    for (&bad) |*p| p.failed = true;
    try testing.expect(try w.step(testing.allocator, &bad, cam, 6050));
    try testing.expect(w.said[0].failed and w.failed());
}

test "the overlay takes the words" {
    var w: Words = .{ .n = 2 };
    w.said[0] = .{ .failed = false, .at = look().center };
    w.said[1] = .{ .failed = true, .at = look().center };
    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(testing.allocator);
    try w.write(testing.allocator, &json, .{ .ink = .{ 1, 0, 0, 1 }, .paper = .{ 1, 1, 1, 1 } }, .{ 0, 0, 0, 1 });
    var store = overlay.Store.init(testing.allocator);
    defer store.deinit();
    try store.applyBatch("lookout.undrawn", json.items);
    try testing.expectEqual(2, store.count());
    try testing.expect(std.mem.indexOf(u8, json.items, "This chart did not open") != null);
}

test "a chart touches the tiles below it and beside it, also over the date line" {
    const box = Chart.of(-74.2, 40.5, -73.9, 40.8, 11).box;
    const at = struct {
        fn tile(z: u8, lon: f64, lat: f64) Tile {
            const n = std.math.exp2(@as(f64, @floatFromInt(z)));
            const w = camera.lonLatToWorld(lon, lat);
            return .{ .z = z, .x = @intFromFloat(w.x * n), .y = @intFromFloat(w.y * n), .state = .drawn };
        }
    }.tile;
    try std.testing.expect(near(at(12, -74.0, 40.6), &.{box}));
    try std.testing.expect(near(at(3, -74.0, 40.6), &.{box}));
    try std.testing.expect(!near(at(12, -72.0, 40.6), &.{box}));
    try std.testing.expect(!near(at(12, -74.0, 40.6), &.{}));
    const pacific = Chart.of(178, 50, 184, 53, 5).box;
    try std.testing.expect(near(at(9, -177, 51), &.{pacific}));
    try std.testing.expect(near(at(9, 179, 51), &.{pacific}));
    try std.testing.expect(!near(at(9, -170, 51), &.{pacific}));
}
