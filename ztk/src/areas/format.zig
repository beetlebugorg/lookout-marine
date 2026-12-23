//! `lookout::format`: text for a person. The core writes it, so each number
//! looks the same in all parts of the app. It needs no chart.

const std = @import("std");
const command = @import("../command.zig");
const ztcl = @import("ztcl");
const Call = command.Call;
const Result = ztcl.Error!ztcl.Value;

pub const run = command.area("format", .{ .position = position, .scale = scale, .band = band });

/// Minutes with three decimals, and with `-short` two: about two meters.
fn position(c: Call) Result {
    try c.count(2, null, "lon lat ?-short bool?");
    const at = try c.place(0);
    const o = try c.options(2, struct { short: bool = false });
    const api = command.app.chart.api;
    var buf: [64]u8 = undefined;
    // The core takes the latitude first.
    const n = (if (o.short) api.fmt_position_compact else api.fmt_position)(at[1], at[0], &buf, buf.len);
    return .{ .str = try c.it.alloc().dupe(u8, buf[0..@min(n, buf.len)]) };
}

/// `1:25,000`
fn scale(c: Call) Result {
    const n = try denominator(c);
    var buf: [64]u8 = undefined;
    const len = command.app.chart.api.fmt_scale(n, &buf, buf.len);
    return .{ .str = try c.it.alloc().dupe(u8, buf[0..@min(len, buf.len)]) };
}

/// The usage band of a scale as a word, such as `Harbor`.
fn band(c: Call) Result {
    const name = command.app.chart.api.band_name(try denominator(c)) orelse return .empty;
    return .{ .str = try c.it.alloc().dupe(u8, std.mem.span(name)) };
}

fn denominator(c: Call) ztcl.Error!f64 {
    try c.count(1, 1, "denominator");
    const n = try c.number(0);
    if (n <= 0) return c.fail("NUMBER", "expected a scale above 0 but got \"{d}\"", .{n});
    return n;
}
