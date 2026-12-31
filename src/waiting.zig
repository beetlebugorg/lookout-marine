//! Where a chart is known and is not ready: its outline, and the words "Chart
//! not ready yet" in it.
//!
//! Without this the place of such a chart looks like empty water, or like the
//! coarse land of the world map. The outline has its place on the earth. The
//! words go to the middle of the part that is in view, so a person who looks at
//! a small piece of a large chart reads them too.
//!
//! The same for a place that a better chart would show with more detail, and that
//! chart is not here (IMO MSC.232, 5.3: say so). There the chart that is here shows, so
//! the words are smaller and stand at the outline, where they cover the least of it.

const std = @import("std");
const camera = @import("charttable").camera;

/// The edges of one chart, in degrees. `lookout_area` of lookout.h.
pub const Area = extern struct { west: f64, south: f64, east: f64, north: f64 };

/// What the chart says about the place of another one. The ones that stand before win
/// where two of them have their words in one place.
pub const Kind = enum(u8) {
    not_ready,
    /// A better chart is on its way.
    on_its_way,
    /// A better chart exists, and it cannot come now.
    not_here,

    pub fn words(k: Kind) []const u8 {
        return switch (k) {
            .not_ready => "Chart not ready yet",
            .on_its_way => "Better chart on its way",
            .not_here => "Better chart not here",
        };
    }

    fn better(k: Kind) bool {
        return k != .not_ready;
    }

    /// Half the width of the plate: the words at 13 points, and 6 points at each side.
    fn plateHalf(k: Kind) f64 {
        return if (k == .on_its_way) 75 else 70.5;
    }
};

pub const Mark = struct { area: Area, kind: Kind = .not_ready };

/// The colors of one scheme: the words, the rim round them, and for a better chart the
/// words, the plate below them, and its edge.
pub const Inks = struct {
    ink: [4]f64,
    paper: [4]f64,
    better: [4]f64 = .{ 0, 0, 0, 1 },
    plate: [4]f64 = .{ 1, 1, 1, 1 },
    edge: [4]f64 = .{ 0, 0, 0, 1 },
};

/// The room that the words take in points
const words_w = 150.0;
const words_h = 26.0;
/// Half the height of the plate of a better chart, and the way from its end to the end
/// of the line
const plate_hh = 11.0;
const plate_gap = 8.0;
/// An outline that is smaller on the screen is only noise.
const outline_min = 8.0;
const outlines_max = 400;
const words_max = 12;

/// The view that something was placed for.
pub const Pose = struct {
    center: camera.Vec2,
    zoom: f64,
    rotation: f64,
    vw: f32,
    vh: f32,

    pub fn of(cam: camera.Camera) Pose {
        return .{ .center = cam.center, .zoom = cam.zoom, .rotation = cam.rotation, .vw = cam.vw, .vh = cam.vh };
    }

    /// True when the words need other places. A small move keeps them, so they
    /// do not swim while the chart moves.
    pub fn wordsMoved(self: Pose, cam: camera.Camera) bool {
        return @abs(self.rotation - cam.rotation) > 0.1 or self.moved(cam, 0.1, 0.2);
    }

    /// True when the view came near the end of the room that the outlines
    /// have. They are seldom made again, as there can be hundreds.
    pub fn outlinesMoved(self: Pose, cam: camera.Camera) bool {
        return self.moved(cam, 0.4, 0.5);
    }

    /// By more than `share` of the view, or by more than `steps` of the zoom.
    fn moved(self: Pose, cam: camera.Camera, share: f64, steps: f64) bool {
        if (self.vw != cam.vw or self.vh != cam.vh) return true;
        if (@abs(self.zoom - cam.zoom) > steps) return true;
        const px = cam.worldToPx();
        const dx = camera.wrapDx(self.center.x, cam.center.x) * px;
        const dy = (self.center.y - cam.center.y) * px;
        return @abs(dx) > cam.vw * share or @abs(dy) > cam.vh * share;
    }
};

const Box = struct {
    x0: f64,
    y0: f64,
    x1: f64,
    y1: f64,

    /// The place of a chart in points from the middle of the view, with north
    /// up. Null for one that goes over the line of the date.
    fn of(x: Area, cam: camera.Camera) ?Box {
        if (!(x.east > x.west and x.north > x.south)) return null;
        const px = cam.worldToPx();
        const nw = camera.lonLatToWorld(x.west, x.north);
        const left = camera.wrapDx(nw.x, cam.center.x) * px;
        return .{
            .x0 = left,
            .x1 = left + (x.east - x.west) / 360 * px,
            .y0 = (nw.y - cam.center.y) * px,
            .y1 = (camera.lonLatToWorld(x.west, x.south).y - cam.center.y) * px,
        };
    }

    /// The part within `hw` and `hh` of the middle, of at least `w` x `h`.
    fn within(b: Box, hw: f64, hh: f64, w: f64, h: f64) ?Box {
        const v: Box = .{ .x0 = @max(b.x0, -hw), .x1 = @min(b.x1, hw), .y0 = @max(b.y0, -hh), .y1 = @min(b.y1, hh) };
        return if (v.x1 - v.x0 < w or v.y1 - v.y0 < h) null else v;
    }
};

/// A batch for the overlay with the outlines in the view and in the room round
/// it, for each turn of the view.
pub fn outlines(a: std.mem.Allocator, json: *std.ArrayList(u8), marks: []const Mark, cam: camera.Camera) !void {
    try json.appendSlice(a, "{\"set\":[");
    const r = std.math.hypot(@as(f64, cam.vw), @as(f64, cam.vh));
    var n: usize = 0;
    for (marks) |m| {
        const x = m.area;
        if (n == outlines_max) break;
        const b = Box.of(x, cam) orelse continue;
        if (b.x1 - b.x0 < outline_min or b.y1 - b.y0 < outline_min or b.within(r, r, 0, 0) == null) continue;
        const better = m.kind.better();
        try json.print(a, "{s}{{\"id\":\"{d}\",\"kind\":\"polyline\",\"color\":\"{s}\",\"width_pt\":{d},\"dash\":{}," ++
            "\"pts\":[[{d},{d}],[{d},{d}],[{d},{d}],[{d},{d}],[{d},{d}]]}}", .{
            if (n > 0) "," else "",           n,       if (better) "better_chart" else "warning",
            @as(f64, if (better) 2 else 1.5), !better, x.west,
            x.north,                          x.east,  x.north,
            x.east,                           x.south, x.west,
            x.south,                          x.west,  x.north,
        });
        n += 1;
    }
    try json.appendSlice(a, "]}");
}

/// A batch with the words, in the part of each chart that is in view when that
/// has room for them
pub fn labels(a: std.mem.Allocator, json: *std.ArrayList(u8), marks: []const Mark, cam: camera.Camera, inks: Inks) !void {
    try json.appendSlice(a, "{\"set\":[");
    const px = cam.worldToPx();
    // In a turned view the words stay in the circle that is always in it.
    const least = @min(cam.vw, cam.vh) / 2;
    const hw = if (cam.rotation != 0) least else cam.vw / 2;
    const hh = if (cam.rotation != 0) least else cam.vh / 2;
    var said: [words_max]Said = undefined;
    var n: usize = 0;
    for (marks) |m| {
        if (n == words_max) break;
        const b = Box.of(m.area, cam) orelse continue;
        const v = b.within(hw, hh, words_w, words_h) orelse continue;
        var places: [3]Said = undefined;
        for (places[0..placesOf(m, b, v, hw, hh, &places)]) |p| {
            const taken = for (said[0..n]) |s| {
                // One place has one line of words, also where it has room for two.
                if (std.meta.eql(s.area, m.area) or @abs(s.mid.x - p.mid.x) < words_w and @abs(s.mid.y - p.mid.y) < words_h) break true;
            } else false;
            if (taken) continue;
            const ll = camera.worldToLonLat(.{ .x = cam.center.x + p.at.x / px, .y = cam.center.y + p.at.y / px });
            try json.print(a, "{s}{{\"id\":\"{d}\",\"kind\":\"canvas\",\"space\":\"points\",\"at\":[{d},{d}],\"cmds\":[[\"sa\"],[\"ta\",\"center\"]", .{ if (n > 0) "," else "", n, ll.x, ll.y });
            if (m.kind.better()) {
                // The words stand level in a turned view, and their middle stays on the line.
                const dx = p.mid.x - p.at.x;
                try plate(a, json, m.kind, .{ .x = dx * @cos(cam.rotation), .y = dx * @sin(cam.rotation) }, inks);
            } else {
                const w = m.kind.words();
                try json.appendSlice(a, ",[\"font\",14,\"bold\"],[\"fs\",");
                try quad(a, json, inks.paper);
                try json.append(a, ']');
                for ([4][2]f64{ .{ -1, 4 }, .{ 1, 4 }, .{ -1, 6 }, .{ 1, 6 } }) |o| try json.print(a, ",[\"T\",{d},{d},\"{s}\"]", .{ o[0], o[1], w });
                try json.appendSlice(a, ",[\"fs\",");
                try quad(a, json, inks.ink);
                try json.print(a, "],[\"T\",0,5,\"{s}\"]", .{w});
            }
            try json.appendSlice(a, "]}");
            said[n] = p;
            n += 1;
            break;
        }
    }
    try json.appendSlice(a, "]}");
}

/// Words of one mark, in points from the middle of the view: their middle, and the point
/// of the chart that holds them.
const Said = struct { area: Area, at: camera.Vec2, mid: camera.Vec2 };

/// The places that the words of `m` can have, the best one first. Those of a better chart
/// stand on its upper line, at the left end or else at the right one. A view that has
/// no end of that line has them in its upper part.
fn placesOf(m: Mark, b: Box, v: Box, hw: f64, hh: f64, out: *[3]Said) usize {
    const x = (v.x0 + v.x1) / 2;
    if (!m.kind.better()) {
        const mid: camera.Vec2 = .{ .x = x, .y = (v.y0 + v.y1) / 2 };
        out[0] = .{ .area = m.area, .at = mid, .mid = mid };
        return 1;
    }
    const half = m.kind.plateHalf();
    var n: usize = 0;
    if (b.y0 - plate_hh >= -hh and b.y0 + plate_hh <= hh and b.x1 - b.x0 >= 2 * (half + plate_gap)) {
        for ([2]f64{ b.x0, b.x1 }, [2]f64{ 1, -1 }) |end, way| {
            const mid = end + way * (half + plate_gap);
            if (@abs(end) > hw or @abs(mid) + half > hw) continue;
            out[n] = .{ .area = m.area, .at = .{ .x = end, .y = b.y0 }, .mid = .{ .x = mid, .y = b.y0 } };
            n += 1;
        }
    }
    if (n > 0) return n;
    const mid: camera.Vec2 = .{ .x = x, .y = v.y0 + (v.y1 - v.y0) / 5 };
    out[0] = .{ .area = m.area, .at = mid, .mid = mid };
    return 1;
}

/// The words of a better chart on their plate, with the middle at `mid`.
fn plate(a: std.mem.Allocator, json: *std.ArrayList(u8), kind: Kind, mid: camera.Vec2, inks: Inks) !void {
    return plateOf(a, json, kind.words(), .{ .w = kind.plateHalf(), .h = plate_hh }, 13, mid, inks);
}

/// Words in bold on a plate of twice `half`.
pub fn plateOf(a: std.mem.Allocator, json: *std.ArrayList(u8), words: []const u8, half: struct { w: f64, h: f64 }, size: f64, mid: camera.Vec2, inks: Inks) !void {
    const l = mid.x - half.w;
    const r = mid.x + half.w;
    const top = mid.y - half.h;
    const low = mid.y + half.h;
    const c = 6.0;
    try json.print(a, ",[\"P\"],[\"M\",{d},{d}],[\"L\",{d},{d}],[\"Q\",{d},{d},{d},{d}],[\"L\",{d},{d}],[\"Q\",{d},{d},{d},{d}]", .{
        l + c, top, r - c, top, r, top, r, top + c, r, low - c, r, low, r - c, low,
    });
    try json.print(a, ",[\"L\",{d},{d}],[\"Q\",{d},{d},{d},{d}],[\"L\",{d},{d}],[\"Q\",{d},{d},{d},{d}],[\"Z\"],[\"fs\",", .{
        l + c, low, l, low, l, low - c, l, top + c, l, top, l + c, top,
    });
    try quad(a, json, inks.plate);
    try json.appendSlice(a, "],[\"F\"],[\"lw\",1.5],[\"ss\",");
    try quad(a, json, inks.edge);
    try json.print(a, "],[\"S\"],[\"font\",{d},\"bold\"],[\"fs\",", .{size});
    try quad(a, json, inks.better);
    try json.print(a, "],[\"T\",{d},{d},\"{s}\"]", .{ mid.x, mid.y + size * 4.5 / 13, words });
}

fn quad(a: std.mem.Allocator, json: *std.ArrayList(u8), c: [4]f64) !void {
    try json.print(a, "[{d},{d},{d},{d}]", .{ c[0], c[1], c[2], c[3] });
}

// ---- tests ------------------------------------------------------------------

const t = std.testing;
const overlay = @import("overlay.zig");

fn look(lon: f64, lat: f64, zoom: f64) camera.Camera {
    const w = camera.lonLatToWorld(lon, lat);
    return .{ .origin = w, .center = w, .zoom = zoom, .vw = 900, .vh = 600 };
}
const test_inks: Inks = .{ .ink = .{ 0, 0, 0, 1 }, .paper = .{ 1, 1, 1, 1 }, .better = .{ 0.5, 0.25, 0.75, 1 } };
const annapolis: Mark = .{ .area = .{ .west = -76.6, .south = 38.9, .east = -76.4, .north = 39.0 } };

/// A number of a batch, which is written with no point when it is whole
fn number(v: std.json.Value) f64 {
    return if (v == .integer) @floatFromInt(v.integer) else v.float;
}

/// How many outlines and how many words
fn counts(areas: []const Mark, cam: camera.Camera) ![2]usize {
    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(t.allocator);
    try outlines(t.allocator, &json, areas, cam);
    const n = std.mem.count(u8, json.items, "polyline");
    json.clearRetainingCapacity();
    try labels(t.allocator, &json, areas, cam, test_inks);
    return .{ n, std.mem.count(u8, json.items, "canvas") };
}

test "the overlay takes the outline and the words of a chart that waits" {
    var store = overlay.Store.init(t.allocator);
    defer store.deinit();
    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(t.allocator);
    try outlines(t.allocator, &json, &.{annapolis}, look(-76.5, 38.95, 11));
    try store.applyBatch("lookout.waiting", json.items);
    json.clearRetainingCapacity();
    try labels(t.allocator, &json, &.{annapolis}, look(-76.5, 38.95, 11), test_inks);
    try store.applyBatch("lookout.waiting.words", json.items);
    try t.expectEqual(2, store.count());
    try t.expect((try store.buildIfNeeded(11, 0, .day, null)).verts.len > 0);
}

test "the words are in view when only a part of the chart is, and when it is turned" {
    // Close, near the corner in the south east: the middle of the chart is far
    // outside.
    var cam = look(-76.402, 38.902, 15);
    for ([_]f64{ 0, 0.8 }, [_][2]f64{ .{ 450, 300 }, .{ 300, 300 } }) |turn, half| {
        cam.rotation = turn;
        var json: std.ArrayList(u8) = .empty;
        defer json.deinit(t.allocator);
        try labels(t.allocator, &json, &.{annapolis}, cam, test_inks);
        const parsed = try std.json.parseFromSlice(std.json.Value, t.allocator, json.items, .{});
        defer parsed.deinit();
        const at = parsed.value.object.get("set").?.array.items[0].object.get("at").?.array.items;
        const w = camera.lonLatToWorld(at[0].float, at[1].float);
        const px = cam.worldToPx();
        try t.expect(@abs(w.x - cam.center.x) * px < half[0] and @abs(w.y - cam.center.y) * px < half[1]);
        try t.expect(at[0].float < annapolis.area.east and at[1].float > annapolis.area.south);
    }
}

test "one that is far away, too small, or over the line of the date says nothing" {
    try t.expectEqual([2]usize{ 1, 1 }, try counts(&.{annapolis}, look(-76.5, 38.95, 11)));
    try t.expectEqual([2]usize{ 1, 0 }, try counts(&.{annapolis}, look(-76.5, 38.95, 7)));
    try t.expectEqual([2]usize{ 0, 0 }, try counts(&.{annapolis}, look(10, 54, 11)));
    try t.expectEqual([2]usize{ 0, 0 }, try counts(&.{annapolis}, look(-76.5, 38.95, 2)));
    try t.expectEqual([2]usize{ 0, 0 }, try counts(&.{.{ .area = .{ .west = 179, .south = 0, .east = -179, .north = 1 } }}, look(180, 0.5, 8)));
    try t.expectEqual([2]usize{ 0, 0 }, try counts(&.{}, look(-76.5, 38.95, 11)));
}

test "charts on each other have their words one time" {
    try t.expectEqual([2]usize{ 3, 1 }, try counts(&.{ annapolis, annapolis, annapolis }, look(-76.5, 38.95, 11)));
}

test "the words follow the view, and the outlines have room round it" {
    const cam = look(-76.5, 38.95, 11);
    const p = Pose.of(cam);
    const near = look(-76.49, 38.95, 11.1);
    try t.expect(!p.wordsMoved(cam) and !p.wordsMoved(near) and !p.outlinesMoved(near));
    const next = look(-76.4, 38.95, 11.3);
    try t.expect(p.wordsMoved(next) and !p.outlinesMoved(next));
    const far = look(-76.1, 38.95, 11);
    try t.expect(p.outlinesMoved(far) and p.outlinesMoved(look(-76.5, 38.95, 12)));
    var turned = cam;
    turned.rotation = 1;
    try t.expect(p.wordsMoved(turned) and !p.outlinesMoved(turned));
}

test "the words of a better chart stand on its line, and in a view inside of it too" {
    const missing: Mark = .{ .area = annapolis.area, .kind = .not_here };
    const Row = struct { zoom: f64, lon: f64, lat: f64 = 38.95, at: [2]f64 };
    for ([_]Row{
        .{ .zoom = 11, .lon = -76.5, .at = .{ -76.6, 39.0 } }, // the left end of the line
        .{ .zoom = 12, .lon = -76.42, .lat = 38.98, .at = .{ -76.4, 39.0 } }, // only the right end is in view
        .{ .zoom = 15, .lon = -76.5, .at = .{ -76.5, 38.95300 } }, // no end is
    }) |c| {
        var json: std.ArrayList(u8) = .empty;
        defer json.deinit(t.allocator);
        try labels(t.allocator, &json, &.{missing}, look(c.lon, c.lat, c.zoom), test_inks);
        const parsed = try std.json.parseFromSlice(std.json.Value, t.allocator, json.items, .{});
        defer parsed.deinit();
        const at = parsed.value.object.get("set").?.array.items[0].object.get("at").?.array.items;
        for (c.at, at) |want, got| try t.expectApproxEqAbs(want, number(got), 0.00001);
        try t.expect(std.mem.indexOf(u8, json.items, "Better chart not here") != null);
        try t.expect(std.mem.indexOf(u8, json.items, "not ready") == null);
        try t.expect(std.mem.indexOf(u8, json.items, "[\"fs\",[0.5,0.25,0.75,1]]") != null);
    }
}

test "in a turned view the words stand on the line, level" {
    var cam = look(-76.5, 38.95, 11);
    cam.rotation = std.math.pi / 2.0; // east is down on the screen
    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(t.allocator);
    try labels(t.allocator, &json, &.{.{ .area = annapolis.area, .kind = .not_here }}, cam, test_inks);
    const parsed = try std.json.parseFromSlice(std.json.Value, t.allocator, json.items, .{});
    defer parsed.deinit();
    const cmds = parsed.value.object.get("set").?.array.items[0].object.get("cmds").?.array.items;
    const text = cmds[cmds.len - 1].array.items;
    try t.expectApproxEqAbs(0, number(text[1]), 0.001);
    try t.expectApproxEqAbs(70.5 + 8 + 4.5, number(text[2]), 0.001);
}

test "two places that meet have their words at the two ends, and one place has them one time" {
    // The second one lies in the first, with the same upper line and the same left end.
    var inner = annapolis.area;
    inner.south = 38.95;
    const cam = look(-76.5, 38.95, 11);
    const two = [_]Mark{ .{ .area = annapolis.area, .kind = .on_its_way }, .{ .area = inner, .kind = .not_here } };
    try t.expectEqual([2]usize{ 2, 2 }, try counts(&two, cam));
    try t.expectEqual([2]usize{ 2, 1 }, try counts(&.{ two[0], two[0] }, cam));
}

test "the overlay draws the outline of a better chart, in each scheme" {
    var store = overlay.Store.init(t.allocator);
    defer store.deinit();
    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(t.allocator);
    try outlines(t.allocator, &json, &.{.{ .area = annapolis.area, .kind = .not_here }}, look(-76.5, 38.95, 11));
    try store.applyBatch("lookout.waiting", json.items);
    for (std.enums.values(overlay.Scheme)) |scheme| {
        const verts = (try store.buildIfNeeded(11, 0, scheme, null)).verts;
        // One quad for each side, so the line has no gaps.
        try t.expectEqual(4 * 6, verts.len);
        const c = overlay.resolve(.better_chart, scheme);
        try t.expectEqual(c, .{ verts[0].r, verts[0].g, verts[0].b, verts[0].a });
    }
}

test "a chart that waits has its words, and not those of a better one at the same place" {
    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(t.allocator);
    // The whole view is inside of both.
    const cam = look(-76.5, 38.95, 15);
    try labels(t.allocator, &json, &.{ .{ .area = annapolis.area, .kind = .on_its_way }, .{ .area = annapolis.area, .kind = .not_here } }, cam, test_inks);
    try t.expectEqual(1, std.mem.count(u8, json.items, "canvas"));
    try t.expect(std.mem.indexOf(u8, json.items, "on its way") != null);
}

test "the outline of a better chart over the line of the date" {
    const over: Mark = .{ .area = .{ .west = 179.8, .south = 0, .east = 180.2, .north = 0.3 }, .kind = .on_its_way };
    try t.expectEqual([2]usize{ 1, 1 }, try counts(&.{over}, look(-179.95, 0.2, 10)));
}
