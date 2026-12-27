//! `lookout::boat`: the position and the numbers of own ship. All is state.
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

pub const run = command.area("boat", .{ .position = position, .value = value });

fn position(c: Call) Result {
    try c.count(0, 0, "");
    const s = command.app.chart.read();
    const name: []const u8 = @tagName(s.fix);
    // A lost position has no numbers: an old place must not look like the boat.
    if (s.fix != .live) return c.list(.{ "state", name });
    return c.list(.{ "state", name, "lon", s.lon, "lat", s.lat });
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
        const known = r.fix != .none;
        const age = @as(f64, @floatFromInt(@max(0, now - (r.at orelse now)))) / 1000;
        o.* = if (known and r.value != null)
            try c.list(.{ "value", r.value.?, "age", age, "state", name })
        else if (known and r.at != null)
            // A position is no number, and a source can have none now.
            try c.list(.{ "age", age, "state", name })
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

const Watch = struct { index: usize, path: Chart.Path };

fn watchJob(x: *Chart, w: Watch) void {
    x.paths[w.index] = w.path;
}

/// For a test, which starts with a new chart.
pub fn forget() void {
    paths = @splat(@splat(0));
}
