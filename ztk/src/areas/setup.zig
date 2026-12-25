//! `lookout::setup`: what the app itself remembers from start to start, each a yes
//! or a no. `done` says whether a person went through the first start. The steps are
//! in `app/setup/`. The flow of the core (`lookout_setup_*`) asks again at each
//! start with no chart, and this app asks one time. `full` says whether the window
//! fills the screen, so a plotter on a boat comes back as it was. `guests` is one
//! text: what the person allows each plugin with a panel (`app/guest.tcl`).

const std = @import("std");
const ztcl = @import("ztcl");
const c_api = @import("../c.zig");
const command = @import("../command.zig");
const Chart = @import("../chart.zig").Chart;

pub const run = command.area("setup", .{ .done = done, .full = full, .guests = guests });

const Flag = struct { name: [:0]const u8, on: bool = false };

/// Only the main thread.
var went_through: Flag = .{ .name = "done" };
var fills: Flag = .{ .name = "full" };

/// A text with room for some hundred rights.
const Text = struct {
    const name = "guests";
    room: [16 * 1024:0]u8 = @splat(0),
    len: usize = 0,

    fn set(t: *Text, new: []const u8) void {
        // Half of a list would say something else than the person did.
        t.len = if (new.len <= t.room.len) new.len else 0;
        @memcpy(t.room[0..t.len], new[0..t.len]);
        t.room[t.len] = 0;
    }
};
var allowed: Text = .{};

/// Reads the settings of the last time, before the chart thread starts.
pub fn recall(ch: *Chart) void {
    const s = ch.store orelse return;
    if (ch.api.store_text(s, c_api.store_setup, Text.name)) |t| allowed.set(std.mem.span(t));
    for ([_]*Flag{ &went_through, &fills }) |f| f.on = ch.api.store_flag(s, c_api.store_setup, f.name, 0) != 0;
}

fn done(c: command.Call) ztcl.Error!ztcl.Value {
    return flag(c, &went_through);
}

fn full(c: command.Call) ztcl.Error!ztcl.Value {
    return flag(c, &fills);
}

/// The value, and with one more word a new one, which the next start has too.
fn flag(c: command.Call, f: *Flag) ztcl.Error!ztcl.Value {
    try c.count(0, 1, "?bool?");
    if (c.args.len == 1) {
        const new = try c.boolean(0);
        if (new != f.on) try command.app.chart.keep(save, Flag{ .name = f.name, .on = new });
        f.on = new;
    }
    return .{ .int = @intFromBool(f.on) };
}

fn save(x: *Chart, f: Flag) void {
    const store = x.store orelse return;
    x.api.store_set_flag(store, c_api.store_setup, f.name, @intFromBool(f.on));
    x.api.store_flush(store);
}

/// The text, and with one more word a new one, which the next start has too.
fn guests(c: command.Call) ztcl.Error!ztcl.Value {
    try c.count(0, 1, "?text?");
    if (c.args.len == 1) {
        const new = try c.text(0);
        if (new.len > allowed.room.len) return c.fail("ARGS", "the text has {d} bytes, and {d} fit", .{ new.len, allowed.room.len });
        if (std.mem.findScalar(u8, new, 0) != null) return c.fail("ARGS", "the text has a zero in it", .{});
        allowed.set(new);
        try command.app.chart.keep(saveText, allowed);
    }
    return .{ .str = try c.it.alloc().dupe(u8, allowed.room[0..allowed.len]) };
}

fn saveText(x: *Chart, t: Text) void {
    const store = x.store orelse return;
    x.api.store_set_text(store, c_api.store_setup, Text.name, &t.room);
    x.api.store_flush(store);
}
