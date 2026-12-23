//! `lookout::mariner`: the settings of the chart display. The preview has one,
//! `scheme`: the colors of the chart by day, at dusk, and at night.

const std = @import("std");
const ztcl = @import("ztcl");
const command = @import("../command.zig");
const Chart = @import("../chart.zig").Chart;
const Call = command.Call;
const Result = ztcl.Error!ztcl.Value;

pub const run = command.area("mariner", .{ .get = get, .set = set });

/// In the order of `tile57_scheme`.
const Scheme = enum(c_int) { day, dusk, night };

/// The app is the only one that sets it, so `get` has the new value at once.
/// Only the main thread.
var scheme: Scheme = .day;

fn get(c: Call) Result {
    try c.count(1, 1, "name");
    try known(c);
    return .{ .str = @tagName(scheme) };
}

fn set(c: Call) Result {
    try c.count(2, 2, "name value");
    try known(c);
    const word = try c.text(1);
    const new = std.meta.stringToEnum(Scheme, word) orelse
        return c.fail("ARGS", "bad scheme \"{s}\": must be day, dusk, or night", .{word});
    try command.app.chart.act(schemeJob, @backingInt(new));
    scheme = new;
    return .empty;
}

fn known(c: Call) ztcl.Error!void {
    if (!std.mem.eql(u8, try c.text(0), "scheme"))
        return c.fail("ARGS", "unknown setting \"{s}\": must be scheme", .{try c.text(0)});
}

// ---- Jobs, on the chart thread -------------------------------------------------

fn schemeJob(x: *Chart, new: c_int) void {
    x.setScheme(new);
}

/// For a test, which starts with a new chart.
pub fn forget() void {
    scheme = .day;
}
