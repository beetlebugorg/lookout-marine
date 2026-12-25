//! Laylines: the two tracks out of the place of the boat for the leg that it sails, one
//! on each tack, 1 mile long, from the direction of the true wind. A boat that points to
//! windward gets the pair of the beat, and one that runs before the wind that of the run.
//!
//! An old wind or an old position takes both lines off the chart, because a line from a
//! wind of half a minute ago is a clear drawing of a guess. It has no panel, so all of it
//! runs in the thread.
//!
//! Copyright (c) 2026 Jeremy Collins

const std = @import("std");
const kit = @import("kit");
const boat = kit.boat;

const wind = "environment.wind.directionTrue";
const heading = "navigation.headingTrue";
const course = "navigation.courseOverGroundTrue";
const speed = "navigation.speedOverGround";
const place = "navigation.position";

/// Below 1 knot the course over ground is the noise of the GPS and says no leg.
const slow = 1852.0 / 3600.0;
const mile = 1852.0;

var lines: [2]boat.Item = .{ .none, .none };
var leg: Leg = .{};
var room: [160]u8 = undefined;

export fn work_init() void {
    draw();
    _ = boat.watch(&.{ wind, place, heading, course, speed }, draw);
    _ = boat.settingsWatch(draw);
}

fn draw() void {
    var p: [2]f64 = undefined;
    const known = boat.position(&p).len == 2 and boat.healthOf(place) == .good;
    if (!known or boat.healthOf(wind) != .good) {
        for (&lines) |*l| {
            if (l.* != .none) boat.itemDelete(l.*);
            l.* = .none;
        }
        return boat.status("main", .waiting, if (known) "It waits for the wind" else "It waits for the position");
    }
    const from = boat.value(wind);
    // Where the bow points, or where the boat goes when it has no compass.
    const way = fresh(heading) orelse if ((fresh(speed) orelse 0) >= slow) fresh(course) else null;
    const beat = leg.update(from, way);
    const angle = if (beat) number("upwind_deg", 45) else number("downwind_deg", 170);
    // The tack names the line. On port tack the wind comes over the port side, so the
    // course is clockwise of the wind, upwind and downwind.
    const to = [2]f64{ fold(from + angle), fold(from - angle) };
    for (&lines, to, [_]boat.Color{ .port, .starboard }) |*l, bearing, color| {
        const end = destination(p, bearing, mile);
        const points = [4]f64{ p[0], p[1], end[0], end[1] };
        if (l.* == .none) l.* = boat.layerLine(&points, color, 1.5, false) else boat.itemCoordsSet(l.*, &points);
    }
    boat.status("main", .running, std.fmt.bufPrint(&room, "{s}: {d:0>3.0}° and {d:0>3.0}°", .{ if (beat) "Upwind" else "Downwind", @round(to[0]), @round(to[1]) }) catch "");
}

fn fresh(path: []const u8) ?f64 {
    return if (boat.healthOf(path) == .good) boat.value(path) else null;
}

/// A setting of the person, or `or_else` when there is none.
fn number(key: []const u8, or_else: f64) f64 {
    var buf: [32]u8 = undefined;
    return std.fmt.parseFloat(f64, boat.setting(key, &buf)) catch or_else;
}

/// The place `meters` along the great circle on `bearing`, as LAT LON
fn destination(from: [2]f64, bearing: f64, meters: f64) [2]f64 {
    const rad = std.math.pi / 180.0;
    const d = meters / 6371008.8;
    const lat = from[0] * rad;
    const north = @sin(lat) * @cos(d) + @cos(lat) * @sin(d) * @cos(bearing * rad);
    const east = std.math.atan2(@sin(bearing * rad) * @sin(d) * @cos(lat), @cos(d) - @sin(lat) * north);
    return .{ std.math.asin(north) / rad, from[1] + east / rad };
}

fn fold(degrees: f64) f64 {
    return @mod(degrees, 360.0);
}

/// How far the bow must go past abeam of the wind before the other pair shows.
/// A boat on a beam reach swings through 90 all the time.
const swing_deg: f64 = 10.0;

/// The leg that the boat sails: a beat to windward or a run before the wind.
pub const Leg = struct {
    beat: bool = true,

    /// `way_deg` is where the bow points, or where the boat goes. With neither
    /// the leg stays as it was.
    pub fn update(self: *Leg, twd_deg: f64, way_deg: ?f64) bool {
        const way = way_deg orelse return self.beat;
        const d = fold(way - twd_deg);
        const off = @min(d, 360.0 - d);
        self.beat = if (self.beat) off <= 90.0 + swing_deg else off < 90.0 - swing_deg;
        return self.beat;
    }
};
