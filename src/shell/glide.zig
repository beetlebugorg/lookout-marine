//! A view that glides to its new place in place of a jump, such as after
//! "Go to", "Show all", or "Back to boat".
//!
//! The new view is set first, and the camera then goes back to the old one and
//! eases from there. One place of the chart leads: the middle of the new view,
//! or own ship while the chart follows it. It moves in a straight line on the
//! screen, whatever the zoom and the turn do at the same time, so own ship that
//! is in its place stays there.

const std = @import("std");
const camera = @import("charttable").camera;

pub const Glide = struct {
    /// A new view that is farther away than this, in lengths of the screen and
    /// in zoom levels, has a way with charts that nobody asked for, and loading
    /// them makes the last part late. It starts `near` its end, with the zoom
    /// and the turn of the end: one picture has all of that way.
    const far = 0.75;
    const levels = 2.0;
    const near = 0.1;
    /// A late frame moves the view by two frames at most, as the camera does.
    const longest_step = 0.033;

    on: bool = false,
    seconds: f64 = 0,
    at: f64 = 0,
    /// The place that leads, where it stood on the screen, and where it goes.
    place: camera.Vec2 = .{ .x = 0, .y = 0 },
    from: [2]f64 = .{ 0, 0 },
    to: [2]f64 = .{ 0, 0 },
    rotation0: f64 = 0,
    turn: f64 = 0,
    zoom0: f64 = 0,
    /// Null when the zoom stays, so that a person can zoom on the way.
    zoom1: ?f64 = null,
    /// Only the turn is left: something else has the place and the zoom now.
    only_turns: bool = false,

    /// `cam` has the new view, and `old` is the view to come from. `lead` is the
    /// place that leads, or null for the middle of the view.
    pub fn start(self: *Glide, cam: *camera.Camera, old: camera.Camera, lead: ?camera.Vec2, seconds: f64) void {
        self.on = false;
        if (seconds <= 0) return;
        const place = lead orelse cam.center;
        const end = cam.worldToScreen(place);
        const rotation1 = cam.rotation;
        const zoom1 = cam.zoom;
        const centre1 = cam.center;

        const whole = 2.0 * std.math.pi;
        var turn = rotation1 - old.rotation;
        cam.rotation = old.rotation;
        cam.zoom = old.zoom;
        cam.center = old.center;
        var begin = cam.worldToScreen(place);
        const dx = begin.x - end.x;
        const dy = begin.y - end.y;
        var long = std.math.hypot(dx, dy);
        if (long > far * @as(f64, @max(cam.vw, cam.vh)) or @abs(zoom1 - old.zoom) > levels) {
            const most = @min(long, near * @as(f64, @min(cam.vw, cam.vh)));
            if (long > 0) begin = .{ .x = end.x + dx * most / long, .y = end.y + dy * most / long };
            long = most;
            turn = 0;
            cam.rotation = rotation1;
            cam.zoom = zoom1;
        }
        self.* = .{
            .seconds = seconds,
            .place = place,
            .from = .{ begin.x, begin.y },
            .to = .{ end.x, end.y },
            .rotation0 = cam.rotation,
            .turn = turn - whole * @round(turn / whole),
            .zoom0 = cam.zoom,
            .zoom1 = if (@abs(zoom1 - cam.zoom) > 1e-9) zoom1 else null,
        };
        // Less than a pixel is no way to go.
        if (long < 1 and self.zoom1 == null and @abs(self.turn) < 1e-4) {
            cam.rotation = rotation1;
            cam.zoom = zoom1;
            cam.center = centre1;
            return;
        }
        self.on = true;
        self.put(cam, 0);
        cam.vel_x = 0;
        cam.vel_y = 0;
        // With no zoom of its own, it leaves a zoom that is on its way alone.
        if (self.zoom1 != null) cam.setTarget();
    }

    /// One frame on. `lead` is where own ship is now, when it leads.
    pub fn tick(self: *Glide, cam: *camera.Camera, dt: f64, lead: ?camera.Vec2) void {
        if (!self.on) return;
        if (lead) |w| self.place = w;
        self.at += @min(dt, longest_step);
        const t = @min(self.at / self.seconds, 1.0);
        // Fast at first and soft at the end.
        const left = 1.0 - t;
        self.put(cam, 1.0 - left * left * left);
        if (self.zoom1 != null) cam.setTarget();
        if (t >= 1.0) self.on = false;
    }

    /// The place and the zoom belong to something else from now on, such as a
    /// finger that pans. The turn goes to its end, about the middle of the view:
    /// without that, a chart that turns to north stays askew.
    pub fn letGo(self: *Glide) void {
        if (!self.on) return;
        if (@abs(self.turn) < 1e-4) return self.stop();
        self.only_turns = true;
        self.zoom1 = null;
    }

    /// The rotation at the end of the turn, or null when nothing turns.
    pub fn goal(self: *const Glide) ?f64 {
        if (!self.on or @abs(self.turn) < 1e-4) return null;
        return self.rotation0 + self.turn;
    }

    /// The view stays where it is now, the turn too.
    pub fn stop(self: *Glide) void {
        self.on = false;
    }

    fn put(self: *Glide, cam: *camera.Camera, e: f64) void {
        cam.rotation = self.rotation0 + self.turn * e;
        if (self.only_turns) return;
        if (self.zoom1) |z| cam.zoom = self.zoom0 + (z - self.zoom0) * e;
        cam.placeAt(
            self.place,
            @floatCast(self.from[0] + (self.to[0] - self.from[0]) * e),
            @floatCast(self.from[1] + (self.to[1] - self.from[1]) * e),
        );
    }
};

const testing = std.testing;

fn testCamera(lon: f64, lat: f64, zoom: f64, degrees: f64) camera.Camera {
    const c = camera.lonLatToWorld(lon, lat);
    return .{ .origin = c, .center = c, .zoom = zoom, .target_zoom = zoom, .rotation = degrees * std.math.pi / 180.0, .vw = 800, .vh = 480, .min_zoom = 2, .max_zoom = 22 };
}

fn expectPose(want: camera.Camera, cam: camera.Camera) !void {
    try testing.expectApproxEqAbs(want.center.x, cam.center.x, 1e-9);
    try testing.expectApproxEqAbs(want.center.y, cam.center.y, 1e-9);
    try testing.expectApproxEqAbs(want.zoom, cam.zoom, 1e-9);
    try testing.expectApproxEqAbs(@cos(want.rotation), @cos(cam.rotation), 1e-9);
    try testing.expectApproxEqAbs(@sin(want.rotation), @sin(cam.rotation), 1e-9);
}

test "a glide ends in the exact view, from near, from far, and with a turn" {
    const olds = [_]camera.Camera{ testCamera(-76.48, 38.97, 14, 0), testCamera(-76.47, 38.98, 12.5, 350), testCamera(-122.4, 37.8, 5, 90), testCamera(179.99, 10, 14, 0) };
    for (olds) |old| {
        const new = testCamera(-76.4767, 38.9763, 14, 10);
        var cam = new;
        var g: Glide = .{};
        g.start(&cam, old, null, 0.4);
        try testing.expect(g.on);
        var frames: usize = 0;
        var before = std.math.hypot(g.from[0] - g.to[0], g.from[1] - g.to[1]);
        while (g.on) : (frames += 1) {
            g.tick(&cam, 1.0 / 60.0, null);
            const s = cam.worldToScreen(new.center);
            const now = std.math.hypot(s.x - 400, s.y - 240);
            try testing.expect(now <= before + 1e-3); // it never goes back
            before = now;
        }
        try testing.expect(frames >= 23 and frames <= 25);
        try expectPose(new, cam);
        try testing.expect(!cam.animating());
    }
}

test "a glide from far away comes in over the last part, with the zoom and the turn of the end" {
    const new = testCamera(-76.4767, 38.9763, 14, 10);
    for ([_]camera.Camera{ testCamera(-122.4, 37.8, 14, 90), testCamera(-76.4767, 38.9763, 9, 0) }) |old| {
        var cam = new;
        var g: Glide = .{};
        g.start(&cam, old, null, 0.4);
        const s = cam.worldToScreen(new.center);
        try testing.expect(std.math.hypot(s.x - 400, s.y - 240) <= 48.01);
        try testing.expectEqual(new.zoom, cam.zoom);
        try testing.expectApproxEqAbs(new.rotation, cam.rotation, 1e-9);
    }
}

test "own ship in its place stays there while the chart turns and a person zooms" {
    const ship = camera.lonLatToWorld(-76.47, 38.98);
    var old = testCamera(-76.4767, 38.9763, 14, 0);
    old.placeAt(ship, 400, 360);
    var cam = old;
    cam.rotation = -2.0;
    cam.placeAt(ship, 400, 360);
    var g: Glide = .{};
    g.start(&cam, old, ship, 0.4);
    cam.zoomToward(1, 400, 360);
    while (g.on) {
        cam.tick(1.0 / 60.0);
        g.tick(&cam, 1.0 / 60.0, ship);
        const s = cam.worldToScreen(ship);
        try testing.expectApproxEqAbs(@as(f64, 400), s.x, 1e-3);
        try testing.expectApproxEqAbs(@as(f64, 360), s.y, 1e-3);
    }
    try testing.expectApproxEqAbs(@as(f64, -2.0), cam.rotation, 1e-9);
    try testing.expect(cam.zoom > 14.9);
}

test "a glide that lets go of the place turns to its end about the middle" {
    const old = testCamera(-76.5, 39.0, 12, 39);
    var cam = old;
    cam.rotation = 0;
    var g: Glide = .{};
    g.start(&cam, old, null, 0.4);
    for (0..5) |_| g.tick(&cam, 0.016, null);
    try testing.expect(cam.rotation > 0.1);
    try testing.expectEqual(0, g.goal().?);
    // A finger moves the chart on the way, and zooms it.
    g.letGo();
    cam.panPx(120, -40);
    cam.zoom += 0.5;
    const at = cam;
    for (0..40) |_| g.tick(&cam, 0.016, null);
    try testing.expect(!g.on);
    try testing.expectApproxEqAbs(0, cam.rotation, 1e-12);
    try testing.expectEqual(at.center, cam.center);
    try testing.expectEqual(at.zoom, cam.zoom);
    try testing.expectEqual(null, g.goal());

    // With no turn, nothing is left of it.
    cam = old;
    cam.panPx(100, 0);
    g.start(&cam, old, null, 0.4);
    try testing.expect(g.on);
    g.letGo();
    try testing.expect(!g.on);
}

test "a glide with no time, or with no way to go, is at its end at once" {
    const new = testCamera(-76.4767, 38.9763, 14, 0);
    var cam = new;
    var g: Glide = .{};
    g.start(&cam, testCamera(-76, 38, 10, 0), null, 0);
    try testing.expect(!g.on);
    try expectPose(new, cam);
    g.start(&cam, new, null, 0.4);
    try testing.expect(!g.on);
    try expectPose(new, cam);
}
