//! `lookout::alert`: the alerts of the plugins. The list is state, because an
//! alarm must not wait for a question.

const std = @import("std");
const ztcl = @import("ztcl");
const command = @import("../command.zig");
const chart = @import("../chart.zig");
const Chart = chart.Chart;
const core = @import("../c.zig");
const Call = command.Call;
const Result = ztcl.Error!ztcl.Value;

pub const run = command.area("alert", .{ .list = list, .ack = ack, .place = place, .show = show });

fn list(c: Call) Result {
    try c.count(0, 0, "");
    return command.app.chart.alerts.value(c.it);
}

fn ack(c: Call) Result {
    try c.count(1, 1, "id");
    try command.app.chart.act(ackJob, try c.whole(0));
    return .empty;
}

fn place(c: Call) Result {
    try c.count(3, 3, "id -command cmd");
    const id = try c.whole(0);
    const o = try c.options(1, struct { command: []const u8 = "" });
    try command.app.chart.ask(o.command, placeJob, id);
    return .empty;
}

fn show(c: Call) Result {
    try c.count(5, 5, "id x0 y0 x1 y1");
    var s: Show = .{ .id = try c.whole(0), .box = undefined };
    for (&s.box, 1..) |*x, i| x.* = try c.number(i);
    if (s.box[2] <= s.box[0] or s.box[3] <= s.box[1]) return c.fail("NUMBER", "expected a box with room in it", .{});
    try command.app.chart.act(showJob, s);
    return .empty;
}

// ---- Jobs, on the chart thread -------------------------------------------------

fn ackJob(x: *Chart, id: i64) void {
    // The alert can be over by now. Then there is nothing to do.
    if (x.h) |h| _ = x.api.alert_ack(h, @bitCast(id));
}

/// Where the vessel of an alert and the boat stand in the chart widget, in points, and
/// the place of the vessel on the earth as `at`, with the `age` of that report in
/// seconds.
/// One that nobody knows is not in the answer. A boat with a lost position is at its
/// last place: the core writes a place for a live one only.
fn placeJob(x: *Chart, a: std.mem.Allocator, id: i64) chart.Failure!chart.Data {
    const h = try x.handle();
    var out: std.ArrayList(chart.Data.Field) = .empty;
    var lon: f64 = 0;
    var lat: f64 = 0;
    var age: f64 = 0;
    if (x.api.alert_place(h, @bitCast(id), &lon, &lat, &age) == 1) {
        try out.append(a, .{ "vessel", try point(a, spot(x, h, lon, lat)) });
        try out.append(a, .{ "age", .{ .number = age } });
        try out.append(a, .{ "at", .{ .list = try a.dupe(chart.Data, &.{ .{ .number = lon }, .{ .number = lat } }) } });
    }
    if (boatSpot(x, h)) |p| try out.append(a, .{ "boat", try point(a, p) });
    return .{ .dict = out.items };
}

const Show = struct { id: i64, box: [4]f64 };

/// Moves the chart so that the vessel of an alert and the boat both lie in the box, in
/// points of the chart widget. The chart keeps its turn. With no place of the vessel
/// nothing moves, and with no place of the boat the vessel goes to the middle.
fn showJob(x: *Chart, s: Show) void {
    const h = x.h orelse return;
    const api = x.api;
    var lon: f64 = 0;
    var lat: f64 = 0;
    var age: f64 = 0;
    if (api.alert_place(h, @bitCast(s.id), &lon, &lat, &age) != 1) return;
    var old: core.View = .{};
    api.get_view(h, &old);
    // The core draws each point on the turn of the world that is nearest to the middle of
    // the chart. From far away, the boat and a vessel on two sides of 180° would stand a
    // whole world apart. So the chart looks at the vessel first. No frame comes between.
    var there = old;
    there.lon = lon;
    there.lat = lat;
    api.set_view(h, &there);
    const ship = spot(x, h, lon, lat);
    const boat = boatSpot(x, h) orelse ship;

    const scale = scaleFor(ship, boat, s.box, api.scale_denominator(h));
    // With follow on, the next frame would take the chart back to the boat.
    api.follow_set(h, 0);
    var v = there;
    api.screen_to_geo(h, @floatCast((ship[0] + boat[0]) / 2), @floatCast((ship[1] + boat[1]) / 2), &v.lon, &v.lat);
    api.set_view(h, &v);
    // The scale of a zoom depends on the latitude, so it is read at the new place.
    v.zoom += api.zoom_delta_for_scale(api.scale_denominator(h), scale);
    api.set_view(h, &v);
    // The middle of the two is in the middle of the chart now, and goes to that of the box.
    const w: f64 = @floatFromInt(x.size.w);
    const high: f64 = @floatFromInt(x.size.h);
    api.screen_to_geo(h, @floatCast(w - (s.box[0] + s.box[2]) / 2), @floatCast(high - (s.box[1] + s.box[3]) / 2), &v.lon, &v.lat);
    api.set_view(h, &v);
    const seconds = x.glide orelse return;
    if (seconds > 0) api.glide_from(h, &old, seconds);
}

/// The chart goes no nearer than this by itself. One that is nearer already stays so.
const nearest: f64 = 15_000;
/// Room for the sign of a vessel at the edge of the box
const edge: f64 = 40;

/// The scale at which two points of the screen, now at the scale `now`, fit in the box
fn scaleFor(a: [2]f64, b: [2]f64, box: [4]f64, now: f64) f64 {
    var fits: f64 = 0;
    for (0..2) |i| {
        const all = box[i + 2] - box[i];
        const room = all - 2 * @min(edge, all / 4);
        fits = @max(fits, now * @abs(a[i] - b[i]) / room);
    }
    return @max(fits, @min(now, nearest));
}

test "the scale for a vessel and the boat: both fit, and it goes no nearer than it must" {
    const box: [4]f64 = .{ 0, 100, 280, 480 };
    // 1000 points apart to the east, and 200 of 280 points are free
    try std.testing.expectApproxEqAbs(100_000, scaleFor(.{ 0, 0 }, .{ 1000, 0 }, box, 20_000), 1e-6);
    // One dot in a small scale
    try std.testing.expectApproxEqAbs(20_000, scaleFor(.{ 5, 5 }, .{ 5, 8 }, box, 2_000_000), 1e-6);
    // On each other
    try std.testing.expectEqual(nearest, scaleFor(.{ 5, 5 }, .{ 5, 5 }, box, 2_000_000));
    // Nearer already, with both in it
    try std.testing.expectEqual(4_000, scaleFor(.{ 5, 5 }, .{ 50, 5 }, box, 4_000));
}

fn spot(x: *Chart, h: *core.Handle, lon: f64, lat: f64) [2]f64 {
    var px: f32 = 0;
    var py: f32 = 0;
    x.api.geo_to_screen(h, lon, lat, &px, &py);
    return .{ px, py };
}

/// Where the boat stands, also when its position was lost: the core writes no place
/// then, and the last one stays in `now`.
fn boatSpot(x: *Chart, h: *core.Handle) ?[2]f64 {
    const now = &x.now;
    if (x.api.own_ship(h, &now.lon, &now.lat) == 0 or (now.lon == 0 and now.lat == 0)) return null;
    return spot(x, h, now.lon, now.lat);
}

fn point(a: std.mem.Allocator, p: [2]f64) chart.Failure!chart.Data {
    return .{ .list = try a.dupe(chart.Data, &.{ .{ .number = p[0] }, .{ .number = p[1] } }) };
}
