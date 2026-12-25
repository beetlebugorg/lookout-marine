//! The datum of the positions that a GPS sends.
//!
//! A chart of today is on WGS 84. A receiver can be set to an old datum, and then
//! each of its positions is beside the right one: 100 to 200 m in Europe on ED 50,
//! 450 m in Japan on the Tokyo datum. The numbers look good, so nobody sees it.
//! Such a receiver sends DTM, with the name of its datum and how far off it is.
//!
//! Lookout warns and corrects nothing. A receiver that states its distance wrong
//! would put the boat at a third place, and to set it right is one setting.

const std = @import("std");
const parser = @import("parser.zig");

/// These lie within a few meters of WGS 84, by the codes of NMEA and of the IHO.
/// WGS 72 is up to 17 m away.
/// The charts of NOAA are on NAD 83, which is one of them (NAR).
const near = [_][]const u8{ "W84", "WGE", "S85", "P90", "PGS", "NAR", "EUT" };

/// Closer than this no chart shows a difference.
const least_m = 10.0;

/// How often the warning is raised while the datum is wrong.
pub const again_ms: i64 = 10_000;

pub const title = "The GPS is not set to WGS 84";

/// The text of the warning, or null when these positions fit the chart. With no
/// `lat` a minute of longitude counts as one at the equator.
pub fn warning(buf: []u8, d: parser.Dtm, lat: ?f64) ?[]const u8 {
    const shrink = @cos(std.math.degreesToRadians(lat orelse 0));
    const off = std.math.hypot(d.lat_m orelse 0, (d.lon_m orelse 0) * shrink);
    if (off < least_m) {
        if (off > 0 or d.code.len == 0) return null;
        for (near) |code| if (std.ascii.eqlIgnoreCase(code, d.code)) return null;
        return "The boat can be beside its true place on the chart. Set the datum of the GPS to WGS 84.";
    }
    // Two digits: the place itself is no better.
    const step: f64 = if (off < 100) 5 else 10;
    return std.fmt.bufPrint(buf, "The boat is about {d:.0} m from its true place on the chart. Set the datum of the GPS to WGS 84.", .{
        @round(off / step) * step,
    }) catch null;
}

const t = std.testing;

fn said(buf: []u8, code: []const u8, lat_m: ?f64, lon_m: ?f64) ?[]const u8 {
    return warning(buf, .{ .code = code, .lat_m = lat_m, .lon_m = lon_m }, null);
}

test "a receiver on WGS 84, or on a datum that is as good as it, warns of nothing" {
    var buf: [160]u8 = undefined;
    for (near) |code| try t.expect(said(&buf, code, 0, 0) == null);
    try t.expect(said(&buf, "W84", null, null) == null);
    try t.expect(said(&buf, "", null, null) == null);
    try t.expect(said(&buf, "999", 1.2, 0.8) == null);
}

test "a receiver on another datum says how far off the boat is" {
    var buf: [160]u8 = undefined;
    try t.expectEqualStrings("The boat is about 450 m from its true place on the chart. Set the datum of the GPS to WGS 84.", said(&buf, "TOY", 355, 280).?);
    try t.expectEqualStrings("The boat is about 15 m from its true place on the chart. Set the datum of the GPS to WGS 84.", said(&buf, "W84", 12, 8).?);
}

test "a minute of longitude gets shorter to the north" {
    var buf: [160]u8 = undefined;
    const d: parser.Dtm = .{ .code = "TOY", .lat_m = 0, .lon_m = 400 };
    try t.expect(std.mem.startsWith(u8, warning(&buf, d, 60).?, "The boat is about 200 m"));
}

test "a receiver that names an old datum with no distance warns too" {
    var buf: [160]u8 = undefined;
    try t.expect(std.mem.startsWith(u8, said(&buf, "EUR", null, null).?, "The boat can be beside its true place"));
    try t.expect(said(&buf, "W72", 0, 0) != null);
}
