//! The box around all charts, for "Show all". The charts of one country can lie on
//! both sides of 180 degrees, as those of Alaska and Guam do. A box from the
//! smallest longitude to the largest one would go around the world there, so this
//! leaves out the widest empty part of the circle.

const std = @import("std");

/// In degrees. `east` can be more than 180 when the box goes over that line.
pub const Box = struct { west: f64, south: f64, east: f64, north: f64 };

/// Null with no box.
pub fn around(boxes: []const Box) ?Box {
    if (boxes.len == 0) return null;
    // Each whole degree of the circle that has a chart
    var on: [360]bool = @splat(false);
    for (boxes) |b| {
        const from = degree(b.west);
        const width = @min(359, @as(usize, @intFromFloat(span(b))) + 1);
        for (0..width + 1) |i| on[(from + i) % 360] = true;
    }
    // The first degree after the widest empty part
    var start: usize = 0;
    var best: usize = 0;
    var empty: usize = 0;
    for (0..720) |i| {
        if (on[i % 360]) {
            if (empty > best) {
                best = empty;
                start = i % 360;
            }
            empty = 0;
        } else empty = @min(360, empty + 1);
    }
    const cut = @as(f64, @floatFromInt(start)) - 180;
    var out: Box = .{ .west = std.math.inf(f64), .south = std.math.inf(f64), .east = -std.math.inf(f64), .north = -std.math.inf(f64) };
    for (boxes) |b| {
        const west = cut + @mod(b.west - cut, 360);
        out.west = @min(out.west, west);
        out.east = @max(out.east, west + span(b));
        out.south = @min(out.south, b.south);
        out.north = @max(out.north, b.north);
    }
    if (out.east - out.west > 360) out.east = out.west + 360;
    return out;
}

/// A longitude as -180 to 180
pub fn wrap(lon: f64) f64 {
    return @mod(lon + 180, 360) - 180;
}

/// The width. A chart over the line of 180 degrees has its east below its west.
fn span(b: Box) f64 {
    const w = b.east - b.west;
    return std.math.clamp(if (w < 0) w + 360 else w, 0, 360);
}

fn degree(lon: f64) usize {
    return @intFromFloat(@min(359, @floor(@mod(lon + 180, 360))));
}

const testing = std.testing;

test "one chart is its own box, and none is no box" {
    const b: Box = .{ .west = -76.6, .south = 38.9, .east = -76.4, .north = 39 };
    try testing.expectEqual(null, around(&.{}));
    try expectBox(b, around(&.{b}).?);
}

test "the box holds a harbor in Maine and one in California" {
    try expectBox(.{ .west = -122.5, .south = 37, .east = -70, .north = 44 }, around(&.{
        .{ .west = -70.5, .south = 43, .east = -70, .north = 44 },
        .{ .west = -122.5, .south = 37, .east = -122, .north = 38 },
    }).?);
}

test "charts on both sides of 180 degrees do not go around the world" {
    // Guam, a chart of the Aleutians over the line, and Maine
    const got = around(&.{
        .{ .west = -71, .south = 43, .east = -70, .north = 44 },
        .{ .west = 144, .south = 13, .east = 145, .north = 14 },
        .{ .west = 178, .south = 51, .east = -178, .north = 53 },
    }).?;
    try expectBox(.{ .west = 144, .south = 13, .east = 290, .north = 53 }, got);
    try testing.expectApproxEqAbs(-143, wrap((got.west + got.east) / 2), 1e-9);
}

test "a chart of the whole world is all of it" {
    const got = around(&.{ .{ .west = -180, .south = -80, .east = 180, .north = 80 }, .{ .west = 10, .south = 50, .east = 11, .north = 51 } }).?;
    try testing.expectApproxEqAbs(360, got.east - got.west, 1e-9);
}

fn expectBox(want: Box, got: Box) !void {
    try testing.expectApproxEqAbs(want.west, got.west, 1e-9);
    try testing.expectApproxEqAbs(want.south, got.south, 1e-9);
    try testing.expectApproxEqAbs(want.east, got.east, 1e-9);
    try testing.expectApproxEqAbs(want.north, got.north, 1e-9);
}
