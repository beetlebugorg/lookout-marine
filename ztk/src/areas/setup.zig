//! `lookout::setup`: what the app itself remembers from start to start, each a yes
//! or a no. `done` says whether a person went through the first start. The steps are
//! in `app/setup/`. The flow of the core (`lookout_setup_*`) asks again at each
//! start with no chart, and this app asks one time. `full` says whether the window
//! fills the screen, so a plotter on a boat comes back as it was. `bar` is a text: the
//! numbers that a person chose for the bar at the foot, or empty for those of the app.

const std = @import("std");
const ztcl = @import("ztcl");
const c_api = @import("../c.zig");
const command = @import("../command.zig");
const Chart = @import("../chart.zig").Chart;

pub const run = command.area("setup", .{ .done = done, .full = full, .bar = bar, .damaged = damaged });

const Flag = struct { name: [:0]const u8, on: bool = false };

/// Only the main thread.
var went_through: Flag = .{ .name = "done" };
var fills: Flag = .{ .name = "full" };
/// The names in the bar, with a comma between them.
const Names = [160:0]u8;
var chosen: Names = @splat(0);
/// The path of a damaged settings file that the core set aside. The store has it.
var aside: []const u8 = "";

/// Reads the settings of the last time, before the chart thread starts.
pub fn recall(ch: *Chart) void {
    aside = "";
    const s = ch.store orelse return;
    if (ch.api.store_aside(s)) |p| aside = std.mem.span(p);
    chosen = @splat(0);
    if (ch.api.store_text(s, c_api.store_setup, "bar")) |t| {
        const text = std.mem.span(t);
        if (text.len < chosen.len) @memcpy(chosen[0..text.len], text);
    }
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

/// The names of the numbers in the bar, and with one more word new ones.
fn bar(c: command.Call) ztcl.Error!ztcl.Value {
    try c.count(0, 1, "?names?");
    if (c.args.len == 1) {
        const text = try c.text(0);
        if (text.len >= chosen.len or std.mem.findScalar(u8, text, 0) != null)
            return c.fail("ARGS", "bad names \"{s}\": they must have at most {d} bytes", .{ text, chosen.len - 1 });
        var new: Names = @splat(0);
        @memcpy(new[0..text.len], text);
        if (!std.mem.eql(u8, &new, &chosen)) try command.app.chart.keep(saveNames, new);
        chosen = new;
    }
    return .{ .str = std.mem.sliceTo(&chosen, 0) };
}

/// The path of the settings file that would not read at this start, else empty.
fn damaged(c: command.Call) ztcl.Error!ztcl.Value {
    try c.count(0, 0, "");
    return .{ .str = aside };
}

fn saveNames(x: *Chart, names: Names) void {
    const store = x.store orelse return;
    x.api.store_set_text(store, c_api.store_setup, "bar", &names);
    x.api.store_flush(store);
}

fn save(x: *Chart, f: Flag) void {
    const store = x.store orelse return;
    x.api.store_set_flag(store, c_api.store_setup, f.name, @intFromBool(f.on));
    x.api.store_flush(store);
}
