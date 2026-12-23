//! `lookout::mariner`: the settings of the chart display. The preview has one,
//! `scheme`: the colors of the chart by day, at dusk, and at night.

const std = @import("std");
const ztcl = @import("ztcl");
const c = @import("../c.zig");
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

fn get(call: Call) Result {
    try call.count(1, 1, "name");
    try known(call);
    return .{ .str = @tagName(scheme) };
}

fn set(call: Call) Result {
    try call.count(2, 2, "name value");
    try known(call);
    const word = try call.text(1);
    const new = std.meta.stringToEnum(Scheme, word) orelse
        return call.fail("ARGS", "bad scheme \"{s}\": must be day, dusk, or night", .{word});
    try command.app.chart.act(schemeJob, @backingInt(new));
    scheme = new;
    return .empty;
}

fn known(call: Call) ztcl.Error!void {
    if (!std.mem.eql(u8, try call.text(0), "scheme"))
        return call.fail("ARGS", "unknown setting \"{s}\": must be scheme", .{try call.text(0)});
}

// ---- Jobs, on the chart thread -------------------------------------------------

fn schemeJob(x: *Chart, new: c_int) void {
    x.setScheme(new);
}

/// Takes the scheme of the last time from the settings, before the chart
/// thread starts. The core gives it to the chart by itself.
pub fn recall(ch: *Chart) void {
    const text = ch.api.store_text(ch.store orelse return, c.store_mariner, "scheme") orelse return;
    const n = std.fmt.parseFloat(f64, std.mem.span(text)) catch return;
    inline for (std.enums.values(Scheme)) |s| {
        if (n == @as(f64, @floatFromInt(@backingInt(s)))) scheme = s;
    }
}

/// For a test, which starts with a new chart.
pub fn forget() void {
    scheme = .day;
}
