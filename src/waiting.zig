//! Where a chart is known and is not ready: its outline, and the words "Chart
//! not ready yet" in it.
//!
//! Without this the place of such a chart looks like empty water, or like the
//! coarse land of the world map. The outline has its place on the earth. The
//! words go to the middle of the part that is in view, so a person who looks at
//! a small piece of a large chart reads them too.

const std = @import("std");
const camera = @import("charttable").camera;

/// The edges of one chart, in degrees. `lookout_area` of lookout.h.
pub const Area = extern struct { west: f64, south: f64, east: f64, north: f64 };

/// The words, and the room that they take in points.
pub const words = "Chart not ready yet";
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
pub fn outlines(a: std.mem.Allocator, json: *std.ArrayList(u8), areas: []const Area, cam: camera.Camera) !void {
    try json.appendSlice(a, "{\"set\":[");
    const r = std.math.hypot(@as(f64, cam.vw), @as(f64, cam.vh));
    var n: usize = 0;
    for (areas) |x| {
        if (n == outlines_max) break;
        const b = Box.of(x, cam) orelse continue;
        if (b.x1 - b.x0 < outline_min or b.y1 - b.y0 < outline_min or b.within(r, r, 0, 0) == null) continue;
        try json.print(a, "{s}{{\"id\":\"{d}\",\"kind\":\"polyline\",\"color\":\"warning\",\"width_pt\":1.5,\"dash\":true," ++
            "\"pts\":[[{d},{d}],[{d},{d}],[{d},{d}],[{d},{d}],[{d},{d}]]}}", .{
            if (n > 0) "," else "", n,       x.west, x.north, x.east, x.north,
            x.east,                 x.south, x.west, x.south, x.west, x.north,
        });
        n += 1;
    }
    try json.appendSlice(a, "]}");
}

/// A batch with the words, in the part of each chart that is in view when that
/// has room for them. `ink` and `paper` are the color of the words and of the
/// rim round them.
pub fn labels(a: std.mem.Allocator, json: *std.ArrayList(u8), areas: []const Area, cam: camera.Camera, ink: [4]f64, paper: [4]f64) !void {
    try json.appendSlice(a, "{\"set\":[");
    const px = cam.worldToPx();
    // In a turned view the words stay in the circle that is always in it.
    const least = @min(cam.vw, cam.vh) / 2;
    const hw = if (cam.rotation != 0) least else cam.vw / 2;
    const hh = if (cam.rotation != 0) least else cam.vh / 2;
    var said: [words_max]camera.Vec2 = undefined;
    var n: usize = 0;
    for (areas) |x| {
        if (n == words_max) break;
        const v = (Box.of(x, cam) orelse continue).within(hw, hh, words_w, words_h) orelse continue;
        const at: camera.Vec2 = .{ .x = (v.x0 + v.x1) / 2, .y = (v.y0 + v.y1) / 2 };
        for (said[0..n]) |s| {
            if (@abs(s.x - at.x) < words_w and @abs(s.y - at.y) < words_h) break;
        } else {
            const ll = camera.worldToLonLat(.{ .x = cam.center.x + at.x / px, .y = cam.center.y + at.y / px });
            try json.print(a, "{s}{{\"id\":\"{d}\",\"kind\":\"canvas\",\"space\":\"points\",\"at\":[{d},{d}],\"cmds\":[[\"sa\"]," ++
                "[\"font\",14,\"bold\"],[\"ta\",\"center\"],[\"fs\",[{d},{d},{d},{d}]]", .{ if (n > 0) "," else "", n, ll.x, ll.y, paper[0], paper[1], paper[2], paper[3] });
            for ([4][2]f64{ .{ -1, 4 }, .{ 1, 4 }, .{ -1, 6 }, .{ 1, 6 } }) |o| try json.print(a, ",[\"T\",{d},{d},\"{s}\"]", .{ o[0], o[1], words });
            try json.print(a, ",[\"fs\",[{d},{d},{d},{d}]],[\"T\",0,5,\"{s}\"]]}}", .{ ink[0], ink[1], ink[2], ink[3], words });
            said[n] = at;
            n += 1;
        }
    }
    try json.appendSlice(a, "]}");
}

// ---- tests ------------------------------------------------------------------

const t = std.testing;
const overlay = @import("overlay.zig");

fn look(lon: f64, lat: f64, zoom: f64) camera.Camera {
    const w = camera.lonLatToWorld(lon, lat);
    return .{ .origin = w, .center = w, .zoom = zoom, .vw = 900, .vh = 600 };
}
const black = [4]f64{ 0, 0, 0, 1 };
const white = [4]f64{ 1, 1, 1, 1 };
const annapolis: Area = .{ .west = -76.6, .south = 38.9, .east = -76.4, .north = 39.0 };

/// How many outlines and how many words
fn counts(areas: []const Area, cam: camera.Camera) ![2]usize {
    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(t.allocator);
    try outlines(t.allocator, &json, areas, cam);
    const n = std.mem.count(u8, json.items, "polyline");
    json.clearRetainingCapacity();
    try labels(t.allocator, &json, areas, cam, black, white);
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
    try labels(t.allocator, &json, &.{annapolis}, look(-76.5, 38.95, 11), black, white);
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
        try labels(t.allocator, &json, &.{annapolis}, cam, black, white);
        const parsed = try std.json.parseFromSlice(std.json.Value, t.allocator, json.items, .{});
        defer parsed.deinit();
        const at = parsed.value.object.get("set").?.array.items[0].object.get("at").?.array.items;
        const w = camera.lonLatToWorld(at[0].float, at[1].float);
        const px = cam.worldToPx();
        try t.expect(@abs(w.x - cam.center.x) * px < half[0] and @abs(w.y - cam.center.y) * px < half[1]);
        try t.expect(at[0].float < annapolis.east and at[1].float > annapolis.south);
    }
}

test "one that is far away, too small, or over the line of the date says nothing" {
    try t.expectEqual([2]usize{ 1, 1 }, try counts(&.{annapolis}, look(-76.5, 38.95, 11)));
    try t.expectEqual([2]usize{ 1, 0 }, try counts(&.{annapolis}, look(-76.5, 38.95, 7)));
    try t.expectEqual([2]usize{ 0, 0 }, try counts(&.{annapolis}, look(10, 54, 11)));
    try t.expectEqual([2]usize{ 0, 0 }, try counts(&.{annapolis}, look(-76.5, 38.95, 2)));
    try t.expectEqual([2]usize{ 0, 0 }, try counts(&.{.{ .west = 179, .south = 0, .east = -179, .north = 1 }}, look(180, 0.5, 8)));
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
