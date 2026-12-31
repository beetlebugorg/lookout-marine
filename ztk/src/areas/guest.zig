//! `lookout::guest`: what the core does for a plugin that this app runs. The app checks
//! the rights of the person before, and the core checks them again.
//!
//!     open ID GRANTS             a place for the plugin. GRANTS is as in lookout_guest_open
//!     close ID FAULT             it ended (0), or it had a fault: the app starts it again (1),
//!                                or a person must (2)
//!     call ID WHAT HANDLE TEXT MORE ?-command CMD?    WHAT is one of `core.GuestCall`
//!     take                       {ID HANDLE KIND STATUS BYTES} for each event of a
//!                                connection, after <<LookoutGuests>>
//!     cores                      how many times the core started. A new one knows no plugin
//!     ships                      {FIELDS NAMES}, again after <<LookoutShips>>

const std = @import("std");
const ztcl = @import("ztcl");
const chart = @import("../chart.zig");
const command = @import("../command.zig");
const core = @import("../c.zig");
const Chart = chart.Chart;
const Data = chart.Data;
const Call = command.Call;
const Result = ztcl.Error!ztcl.Value;

pub const run = command.area("guest", .{ .open = open, .close = close, .call = call, .take = take, .ships = ships, .cores = cores });

const Open = struct { id: [:0]const u8, grants: []const u8 };

fn open(c: Call) Result {
    try c.count(2, 2, "id grants");
    try command.app.chart.act(openJob, Open{ .id = try c.it.alloc().dupeSentinel(u8, try c.text(0), 0), .grants = try c.text(1) });
    return .empty;
}

const Close = struct { id: [:0]const u8, fault: c_int };

fn close(c: Call) Result {
    try c.count(2, 2, "id fault");
    try command.app.chart.act(closeJob, Close{ .id = try c.it.alloc().dupeSentinel(u8, try c.text(0), 0), .fault = @intCast(std.math.clamp(try c.whole(1), 0, 2)) });
    return .empty;
}

const One = struct { id: [:0]const u8, what: core.GuestCall, handle: i64, text: []const u8, more: []const u8 };

fn call(c: Call) Result {
    const words = "id what handle text more ?-command cmd?";
    try c.count(5, 7, words);
    const what = std.meta.stringToEnum(core.GuestCall, try c.text(1)) orelse return c.fail("ARGS", "unknown call \"{s}\"", .{try c.text(1)});
    const one: One = .{
        .id = try c.it.alloc().dupeSentinel(u8, try c.text(0), 0),
        .what = what,
        .handle = try c.whole(2),
        .text = try ztcl.more.toBytes(c.it, try c.text(3)),
        .more = try ztcl.more.toBytes(c.it, try c.text(4)),
    };
    const o = try c.options(5, struct { command: []const u8 = "" });
    // What a plugin saves must stay when the app closes.
    if (o.command.len > 0) try command.app.chart.ask(o.command, askJob, one) else try command.app.chart.keep(callJob, one);
    return .empty;
}

fn take(c: Call) Result {
    try c.count(0, 0, "");
    const v = try command.app.chart.guests.take(c.it);
    // The core can have more, and there is room for it now.
    try command.app.chart.act(nothing, {});
    return v;
}

fn ships(c: Call) Result {
    try c.count(0, 0, "");
    const g = &command.app.chart.guests;
    const first = !g.asked.load(.acquire);
    const v = try g.shipsValue(c.it);
    if (first) try command.app.chart.act(nothing, {});
    return v;
}

fn cores(c: Call) Result {
    try c.count(0, 0, "");
    return .{ .int = command.app.chart.read().cores };
}

// ---- Jobs, on the chart thread -------------------------------------------------

/// Each job ends with a look at what is new.
fn nothing(_: *Chart, _: void) void {}

fn openJob(x: *Chart, o: Open) void {
    if (x.h) |h| _ = x.api.guest_open(h, o.id, o.grants.ptr, o.grants.len);
}

fn closeJob(x: *Chart, o: Close) void {
    if (x.h) |h| x.api.guest_close(h, o.id, o.fault);
}

fn callJob(x: *Chart, o: One) void {
    const h = x.h orelse return;
    _ = x.api.guest_call(h, o.id, o.what, o.handle, o.text.ptr, o.text.len, o.more.ptr, o.more.len, null, 0);
}

fn askJob(x: *Chart, a: std.mem.Allocator, o: One) chart.Failure!Data {
    const h = try x.handle();
    if (o.what != .load) {
        const n = x.api.guest_call(h, o.id, o.what, o.handle, o.text.ptr, o.text.len, o.more.ptr, o.more.len, null, 0);
        return if (n < 0) x.fail("it was refused") else .{ .int = n };
    }
    var room: []u8 = &.{};
    while (true) {
        const n = x.api.guest_call(h, o.id, .load, 0, o.text.ptr, o.text.len, "", 0, room.ptr, room.len);
        // A key that nobody saved
        if (n < 0) return .{ .bytes = "" };
        const size: usize = @intCast(n);
        if (size <= room.len) return .{ .bytes = room[0..size] };
        room = try a.alloc(u8, size);
    }
}
