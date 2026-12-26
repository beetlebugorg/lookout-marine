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
    coming,
    /// A better chart exists, and it cannot come now.
    not_here,

    pub fn words(k: Kind) []const u8 {
        return switch (k) {
            .not_ready => "Chart not ready yet",
            .coming => "Better chart on its way",
            .not_here => "Better chart not here",
        };
    }

    fn better(k: Kind) bool {
        return k != .not_ready;
    }
};

pub const Mark = struct { area: Area, kind: Kind = .not_ready };

/// The colors of one scheme: the words, the rim round them, and the words of a better
/// chart.
pub const Inks = struct { ink: [4]f64, paper: [4]f64, better: [4]f64 = .{ 0, 0, 0, 1 } };

/// The room that the words take in points
const words_w = 150.0;
const words_h = 26.0;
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
        try json.print(a, "{s}{{\"id\":\"{d}\",\"kind\":\"polyline\",\"color\":\"{s}\",\"width_pt\":1.5,\"dash\":{}," ++
            "\"pts\":[[{d},{d}],[{d},{d}],[{d},{d}],[{d},{d}],[{d},{d}]]}}", .{
            if (n > 0) "," else "", n,       if (better) "better_chart" else "warning",
            !better,                x.west,  x.north,
            x.east,                 x.north, x.east,
            x.south,                x.west,  x.south,
            x.west,                 x.north,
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
    var said: [words_max]camera.Vec2 = undefined;
    var n: usize = 0;
    for (marks) |m| {
        const x = m.area;
        if (n == words_max) break;
        const b = Box.of(x, cam) orelse continue;
        const v = b.within(hw, hh, words_w, words_h) orelse continue;
        const at: camera.Vec2 = .{
            .x = (v.x0 + v.x1) / 2,
            // Below the upper line, or in the upper part of a view that has no such line.
            .y = if (!m.kind.better()) (v.y0 + v.y1) / 2 else if (b.y0 >= -hh) b.y0 + words_h / 2 else v.y0 + (v.y1 - v.y0) / 5,
        };
        for (said[0..n]) |s| {
            if (@abs(s.x - at.x) < words_w and @abs(s.y - at.y) < words_h) break;
        } else {
            const ll = camera.worldToLonLat(.{ .x = cam.center.x + at.x / px, .y = cam.center.y + at.y / px });
            const w = m.kind.words();
            try json.print(a, "{s}{{\"id\":\"{d}\",\"kind\":\"canvas\",\"space\":\"points\",\"at\":[{d},{d}],\"cmds\":[[\"sa\"]," ++
                "[\"font\",{d},\"bold\"],[\"ta\",\"center\"],[\"fs\",", .{ if (n > 0) "," else "", n, ll.x, ll.y, @as(u8, if (m.kind.better()) 11 else 14) });
            try quad(a, json, inks.paper);
            try json.append(a, ']');
            for ([4][2]f64{ .{ -1, 4 }, .{ 1, 4 }, .{ -1, 6 }, .{ 1, 6 } }) |o| try json.print(a, ",[\"T\",{d},{d},\"{s}\"]", .{ o[0], o[1], w });
            try json.appendSlice(a, ",[\"fs\",");
            try quad(a, json, if (m.kind.better()) inks.better else inks.ink);
            try json.print(a, "],[\"T\",0,5,\"{s}\"]]}}", .{w});
            said[n] = at;
            n += 1;
        }
    }
    try json.appendSlice(a, "]}");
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

test "the words of a better chart stand at the outline, and in a view inside of it too" {
    const missing: Mark = .{ .area = annapolis.area, .kind = .not_here };
    const Row = struct { zoom: f64, lat: f64, at: f64 };
    for ([_]Row{ .{ .zoom = 11, .lat = 38.95, .at = 38.99653 }, .{ .zoom = 15, .lat = 38.95, .at = 38.95300 } }) |c| {
        var json: std.ArrayList(u8) = .empty;
        defer json.deinit(t.allocator);
        try labels(t.allocator, &json, &.{missing}, look(-76.5, c.lat, c.zoom), test_inks);
        const parsed = try std.json.parseFromSlice(std.json.Value, t.allocator, json.items, .{});
        defer parsed.deinit();
        const at = parsed.value.object.get("set").?.array.items[0].object.get("at").?.array.items;
        try t.expectApproxEqAbs(c.at, at[1].float, 0.00001);
        try t.expect(std.mem.indexOf(u8, json.items, "Better chart not here") != null);
        try t.expect(std.mem.indexOf(u8, json.items, "not ready") == null);
        try t.expect(std.mem.indexOf(u8, json.items, "[\"fs\",[0.5,0.25,0.75,1]]") != null);
    }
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
    try labels(t.allocator, &json, &.{ .{ .area = annapolis.area, .kind = .coming }, .{ .area = annapolis.area, .kind = .not_here } }, cam, test_inks);
    try t.expectEqual(1, std.mem.count(u8, json.items, "canvas"));
    try t.expect(std.mem.indexOf(u8, json.items, "on its way") != null);
}

test "the outline of a better chart over the line of the date" {
    const over: Mark = .{ .area = .{ .west = 179.8, .south = 0, .east = 180.2, .north = 0.3 }, .kind = .coming };
    try t.expectEqual([2]usize{ 1, 1 }, try counts(&.{over}, look(-179.95, 0.2, 10)));
}
