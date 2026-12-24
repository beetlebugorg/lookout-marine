//! `lookout::raster`: the pictures of charts under the chart. `list` and
//! `hidechart` are state, the others are actions (`../pictures.zig`). To add a
//! picture and to remove it is work of `lookout::library`.

const ztcl = @import("ztcl");
const command = @import("../command.zig");
const Chart = @import("../chart.zig").Chart;
const Call = command.Call;
const Result = ztcl.Error!ztcl.Value;

pub const run = command.area("raster", .{ .list = list, .select = select, .next = next, .hidechart = hidechart });

/// A dict for each layer, with its index as the place in the list.
fn list(c: Call) Result {
    try c.count(0, 0, "");
    const s = command.app.chart.read().pictures;
    const a = c.it.alloc();
    const out = try a.alloc(ztcl.Value, s.count);
    @memset(out, .empty);
    for (out, s.layers[0..s.count], 0..) |*o, l, i| o.* = try c.list(.{
        "name",   ztcl.Value{ .str = try a.dupe(u8, l.name[0..l.len]) },
        "here",   ztcl.Value{ .int = @intFromBool(l.here) },
        "shown",  ztcl.Value{ .int = @intFromBool(l.shown) },
        "active", ztcl.Value{ .int = @intFromBool(s.active == i) },
    });
    return ztcl.value.newList(a, out);
}

/// `-1` is none over this view.
fn select(c: Call) Result {
    try c.count(1, 1, "index");
    const i = try c.whole(0);
    if (i < -1 or i >= command.app.chart.read().pictures.count) return c.fail("ARGS", "no picture \"{s}\"", .{try c.text(0)});
    try command.app.chart.keep(selectJob, @as(i32, @intCast(i)));
    return .empty;
}

fn next(c: Call) Result {
    try c.count(0, 0, "");
    try command.app.chart.keep(nextJob, {});
    return .empty;
}

/// Where a picture is, the chart does not cover it.
fn hidechart(c: Call) Result {
    try c.count(0, 1, "?bool?");
    if (c.args.len == 0) return .{ .int = @intFromBool(command.app.chart.read().pictures.alone) };
    try command.app.chart.keep(hideJob, try c.boolean(0));
    return .empty;
}

// ---- Jobs, on the chart thread -------------------------------------------------

fn selectJob(ch: *Chart, i: i32) void {
    const h = ch.h orelse return;
    ch.api.raster_select(h, i);
    ch.pictures.keep(ch, h);
}
fn nextJob(ch: *Chart, _: void) void {
    const h = ch.h orelse return;
    ch.api.raster_cycle(h);
    ch.pictures.keep(ch, h);
}
fn hideJob(ch: *Chart, on: bool) void {
    const h = ch.h orelse return;
    ch.api.set_chart_hidden(h, @intFromBool(on));
    ch.pictures.keep(ch, h);
}
