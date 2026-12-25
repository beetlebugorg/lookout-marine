//! `lookout::boat`: the position and the numbers of own ship. All is state, but
//! `device`, which gives the core a position of this device.
//!
//! The core knows many numbers, so the chart thread reads only those that a
//! screen asked for. The first `value` of a path starts it, and says `none`
//! until the next frame. `<<LookoutBoat>>` then says to read again.

const std = @import("std");
const ztcl = @import("ztcl");
const command = @import("../command.zig");
const state = @import("../state.zig");
const Chart = @import("../chart.zig").Chart;
const Call = command.Call;
const Value = ztcl.Value;
const Result = ztcl.Error!Value;

pub const run = command.area("boat", .{ .position = position, .value = value, .device = device });

fn position(c: Call) Result {
    try c.count(0, 0, "");
    const s = command.app.chart.read();
    const name: []const u8 = @tagName(s.fix);
    // A lost position has no numbers: an old place must not look like the boat.
    if (s.fix != .live) return c.list(.{ "state", name });
    if (s.device) |m| return c.list(.{ "state", name, "lon", s.lon, "lat", s.lat, "accuracy", m });
    return c.list(.{ "state", name, "lon", s.lon, "lat", s.lat });
}

/// `off`, or `LON LAT ACCURACY ?-course DEGREES? ?-speed MPS? ?-age SECONDS?`
fn device(c: Call) Result {
    const words = "off | lon lat accuracy ?-course degrees? ?-speed mps? ?-age seconds?";
    try c.count(1, null, words);
    if (c.args.len == 1) {
        if (!std.mem.eql(u8, try c.text(0), "off")) return c.fail("ARGS", "expected \"{s}\"", .{words});
        try command.app.chart.act(offJob, {});
        return .empty;
    }
    try c.count(3, null, words);
    const at = try c.place(0);
    const o = try c.options(3, struct { course: ?f64 = null, speed: ?f64 = null, age: f64 = 0 });
    try command.app.chart.act(fixJob, DeviceFix{ .at = at, .accuracy = try c.number(2), .course = o.course, .speed = o.speed, .age = o.age });
    return .empty;
}

/// The paths that the chart thread reads, in the order of `State.values`. Only
/// the main thread.
var paths: [state.max_values]Chart.Path = @splat(@splat(0));

fn value(c: Call) Result {
    try c.count(1, null, "path ?path ...?");
    const ch = command.app.chart;
    const out = try c.it.alloc().alloc(Value, c.args.len);
    @memset(out, .empty);
    const s = ch.read();
    const now = ch.clock();
    for (out, 0..) |*o, i| {
        const r = s.values[try index(c, try c.text(i))];
        const name: []const u8 = @tagName(r.fix);
        const v = if (r.fix == .none) null else r.value;
        o.* = if (v) |x|
            try c.list(.{ "value", x, "age", @as(f64, @floatFromInt(@max(0, now - (r.at orelse now)))) / 1000, "state", name })
        else
            try c.list(.{ "state", name });
    }
    return ztcl.value.newList(c.it.alloc(), out);
}

fn index(c: Call, path: []const u8) ztcl.Error!usize {
    if (path.len == 0 or path.len >= @sizeOf(Chart.Path) or std.mem.findScalar(u8, path, 0) != null)
        return c.fail("ARGS", "bad path \"{s}\": it must have 1 to {d} bytes", .{ path, @sizeOf(Chart.Path) - 1 });
    for (&paths, 0..) |*p, i| {
        if (p[0] == 0) {
            var new: Chart.Path = @splat(0);
            @memcpy(new[0..path.len], path);
            try command.app.chart.act(watchJob, Watch{ .index = i, .path = new });
            p.* = new;
            return i;
        }
        if (std.mem.eql(u8, std.mem.sliceTo(p, 0), path)) return i;
    }
    return c.fail("FULL", "the app reads {d} numbers of the boat already", .{state.max_values});
}

// ---- Jobs, on the chart thread -------------------------------------------------

const DeviceFix = struct { at: [2]f64, accuracy: f64, course: ?f64, speed: ?f64, age: f64 };

fn fixJob(x: *Chart, f: DeviceFix) void {
    const h = x.h orelse return;
    const nan = std.math.nan(f64);
    _ = x.api.device_fix(h, f.at[0], f.at[1], f.accuracy, f.course orelse nan, f.speed orelse nan, f.age);
}

fn offJob(x: *Chart, _: void) void {
    if (x.h) |h| x.api.device_off(h);
}

const Watch = struct { index: usize, path: Chart.Path };

fn watchJob(x: *Chart, w: Watch) void {
    x.paths[w.index] = w.path;
}

/// For a test, which starts with a new chart.
pub fn forget() void {
    paths = @splat(@splat(0));
}
