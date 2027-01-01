//! Own ship on the chart, on the interface 1.0.0 of the plugins: the boat, the line of its
//! bow, its course, and where it has been.
//!
//!   hull     the boat, turned to the true heading. With no compass it is the course over
//!            ground, once the boat makes way
//!   bow      a line of 0.1 mile where the bow points. It goes when nothing says where that
//!            is, and when the boat makes no way
//!   course   as long as the boat travels in the time that the person set. In a tide this is
//!            another line than the bow
//!   ring     the end of the course line, in one size at each zoom
//!   track    up to 600 places where the boat was
//!   last     an open hull at the last place, while the position is lost
//!
//! With no position, `last` takes the place of the hull, and the two lines go: nobody knows
//! where the boat points or goes. The open hull stays until a new position comes, or until the
//! person switches off what gave it.
//!
//! Copyright (c) 2026 Jeremy Collins

const std = @import("std");
const lookout = @import("lookout");
const nav = @import("nav");
const Bow = @import("bow.zig").Bow;
const trk = @import("track.zig");
const boat = lookout.boat;

const place = "navigation.position";
const heading = "navigation.headingTrue";
const magnetic = "navigation.headingMagnetic";
const course = "navigation.courseOverGroundTrue";
const speed = "navigation.speedOverGround";

/// 0.1 mile, as the line of an AIS ship, so the boat and the ships have one scale.
const bow_m = nav.nm(0.1);

/// Below 0.1 knot the course is the noise of the GPS, and a boat at anchor would show a line
/// that swings through the compass. Above it the line gets shorter as the boat slows down.
const still_mps = 0.05;

/// A place joins the track when it is 2 meters away. The time sorts out the same place that
/// comes two times, with a new heading for example.
const track_min_ms = 500;
const track_min_m = 2.0;

var hull: lookout.Symbol = .{ .symbol = .boat, .color = .boat, .follow = true };
var last: lookout.Symbol = .{ .symbol = .boat, .color = .boat, .old = true };
var bow_line: lookout.Line = .{ .color = .boat, .width = 2, .follow = true };
var course_line: lookout.Line = .{ .color = .boat, .follow = true };
var ring: lookout.Symbol = .{ .symbol = .ring, .color = .boat };
var track_line: lookout.Line = .{ .color = .track };

var bow: Bow = .{};
var track: trk.Track = .{};
var known: ?nav.Point = null;

// No local variables: the stack of a module is small.
var points: [trk.max_points]nav.Point = undefined;
var flat: [2 * trk.max_points]f64 = undefined;
var words: [120]u8 = undefined;

export fn work_init() void {
    draw();
    _ = boat.watch(&.{ place, heading, magnetic, course, speed }, draw);
    _ = boat.settingsWatch(draw);
}

fn draw() void {
    const at = here() orelse return lost();
    known = at;
    last.hide();

    // The compass says where the bow points, and the GPS where the boat goes. The words on
    // the page say which one it is.
    const compass = fresh(heading);
    const way = fresh(course);
    const sog = fresh(speed);
    const live = bow.update(compass, way, sog);
    hull.show(at.lat, at.lon, bow.hull_deg);
    if (live != null and bow.under_way) line(&bow_line, at, at.destination(live.?, bow_m)) else bow_line.hide();

    const reach = (sog orelse 0) * 60 * number("vector_min", 6);
    if (way != null and (sog orelse 0) > still_mps and reach > 0) {
        const tip = at.destination(way.?, reach);
        line(&course_line, at, tip);
        ring.show(tip.lat, tip.lon, 0);
    } else {
        course_line.hide();
        ring.hide();
    }

    // The time of the place and not of now: with a slow GPS one place comes some times.
    const age = boat.age(place);
    const taken: i64 = @intFromFloat((boat.clock() - (if (std.math.isFinite(age)) age else 0)) * 1000);
    if (track.consider(taken, at, track_min_ms, track_min_m) or track_line.item == .none) {
        const n = track.copy(&points);
        for (points[0..n], 0..) |p, i| flat[2 * i ..][0..2].* = .{ p.lat, p.lon };
        if (n >= 2) track_line.show(flat[0 .. 2 * n]) else track_line.hide();
    }

    const from = if (compass != null)
        "heading from the compass"
    else if (live != null)
        "heading from GPS course"
    else if (way != null)
        "no heading, too slow for the GPS course"
    else
        "no heading";
    const why = if (compass == null and fresh(magnetic) != null) ", magnetic compass, no variation" else "";
    boat.status("main", .running, std.fmt.bufPrint(&words, "tracking, {s}{s}", .{ from, why }) catch "");
}

fn lost() void {
    hull.hide();
    bow_line.hide();
    course_line.hide();
    ring.hide();
    // Nothing gives a position any more, so the person knows that there is none.
    if (boat.healthOf(place) == .none) known = null;
    if (known) |at| last.show(at.lat, at.lon, bow.hull_deg) else {
        last.hide();
        track_line.hide();
    }
    boat.status("main", .waiting, "no position");
}

fn here() ?nav.Point {
    if (boat.healthOf(place) != .good) return null;
    var p: [2]f64 = undefined;
    if (boat.position(&p).len != 2) return null;
    const at: nav.Point = .{ .lat = p[0], .lon = p[1] };
    return if (at.valid()) at else null;
}

fn line(l: *lookout.Line, from: nav.Point, to: nav.Point) void {
    l.show(&.{ from.lat, from.lon, to.lat, to.lon });
}

fn fresh(path: []const u8) ?f64 {
    return if (boat.healthOf(path) == .good) boat.value(path) else null;
}

/// A setting of the person, or `or_else` when there is none
fn number(key: []const u8, or_else: f64) f64 {
    var buf: [32]u8 = undefined;
    return std.fmt.parseFloat(f64, boat.setting(key, &buf)) catch or_else;
}
