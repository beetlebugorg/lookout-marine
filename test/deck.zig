//! A Lookout with no window and no chart, for ztk/test/sim: the real plugins,
//! the real host, and the real stores. Ten times a second it writes what the
//! core knows, as test/sim/watch.tcl does for the app:
//!   saw MILLISECONDS STATE LONGITUDE LATITUDE SPEED COURSE
//!   table MILLISECONDS JSON     the rows of the vessels, once a second
//!   alerts MILLISECONDS JSON
//! It takes the arguments of that script. Only LAST counts, in seconds:
//!   LOOKOUT_NMEA=HOST:PORT LOOKOUT_PLUGINS=DIR lookout-deck SCRIPT LAST ...

const std = @import("std");
const host = @import("host");

/// See src/plugin_dev_main.zig.
pub const std_options: std.Options = .{ .signal_stack_size = 128 * 1024 };

const broker = host.broker;
const ais = "org.beetlebug.ais";

const NoChart = struct {
    fn apply(_: ?*anyopaque, _: []const u8, _: []const u8) anyerror!void {}
    fn remove(_: ?*anyopaque, _: []const u8) void {}
};

fn env(name: [*:0]const u8) ?[]const u8 {
    return std.mem.span(std.c.getenv(name) orelse return null);
}

pub fn main(init: std.process.Init) !void {
    const alloc = std.heap.c_allocator;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const last: i64 = @intFromFloat(1000 * try std.fmt.parseFloat(f64, args[2]));
    const nmea = env("LOOKOUT_NMEA") orelse return error.NoGateway;
    const colon = std.mem.lastIndexOfScalar(u8, nmea, ':') orelse return error.NoGateway;

    var vessels = try host.store.Store.init(alloc);
    var targets = host.aisstore.AisStore.init(alloc);
    var chart: u8 = 0;
    var br = broker.Broker.init(alloc, &vessels, &targets, .{ .ctx = &chart, .applyFn = NoChart.apply, .removeFn = NoChart.remove });
    var h = host.Host.init(alloc, &br, .{
        .nmea_host = nmea[0..colon],
        .nmea_port = try std.fmt.parseInt(u16, nmea[colon + 1 ..], 10),
    });
    try h.loadDir(env("LOOKOUT_PLUGINS") orelse return error.NoPlugins);
    try h.start();

    var out: std.ArrayList(u8) = .empty;
    const begin = broker.monoMs();
    var look: i64 = 0;
    while (look * 100 < last) : (look += 1) {
        // Each look has its own time, so a slow one does not move the next.
        broker.sleepMs(@intCast(@max(0, begin + look * 100 - broker.monoMs())));
        out.clearRetainingCapacity();
        const now = broker.wallMs();
        const place = vessels.readElected("navigation.position", now);
        const live = if (place) |p| !p.stale and p.value == .position else false;
        try out.print(alloc, "saw {d} {s}", .{ now, if (live) "live" else if (place == null) "none" else "lost" });
        if (live) try out.print(alloc, " {d} {d}", .{ place.?.value.position.lon, place.?.value.position.lat }) else try out.appendSlice(alloc, " - -");
        for ([_][]const u8{ "navigation.speedOverGround", "navigation.courseOverGroundTrue" }) |path| {
            const r = vessels.reading(path, now);
            if (r.state == .live) try out.print(alloc, " {d}", .{r.value}) else try out.appendSlice(alloc, " -");
        }
        try out.print(alloc, "\nalerts {d} ", .{now});
        try br.alertsJson(&out);
        if (@mod(look, 10) == 0) {
            _ = br.setTableOpen(ais, "targets", true);
            try out.print(alloc, "\ntable {d} ", .{broker.wallMs()});
            if (!try br.tableRowsJson(ais, "targets", "", true, &out)) try out.appendSlice(alloc, "{\"rows\":[]}");
        }
        try out.append(alloc, '\n');
        var rest: []const u8 = out.items;
        while (rest.len > 0) {
            const n = std.c.write(1, rest.ptr, rest.len);
            if (n <= 0) return error.NobodyListens;
            rest = rest[@intCast(n)..];
        }
    }
    _ = std.c.write(1, "end\n", 4);
    h.stop();
}
