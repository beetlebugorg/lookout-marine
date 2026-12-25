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

pub const run = command.area("alert", .{ .list = list, .ack = ack, .place = place });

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
        try out.append(a, .{ "vessel", try point(x, a, h, lon, lat) });
        try out.append(a, .{ "age", .{ .number = age } });
        try out.append(a, .{ "at", .{ .list = try a.dupe(chart.Data, &.{ .{ .number = lon }, .{ .number = lat } }) } });
    }
    const now = &x.now;
    const known = x.api.own_ship(h, &now.lon, &now.lat) != 0 and (now.lon != 0 or now.lat != 0);
    if (known) try out.append(a, .{ "boat", try point(x, a, h, now.lon, now.lat) });
    return .{ .dict = out.items };
}

fn point(x: *Chart, a: std.mem.Allocator, h: *core.Handle, lon: f64, lat: f64) chart.Failure!chart.Data {
    var px: f32 = 0;
    var py: f32 = 0;
    x.api.geo_to_screen(h, lon, lat, &px, &py);
    return .{ .list = try a.dupe(chart.Data, &.{ .{ .number = px }, .{ .number = py } }) };
}
