//! `lookout::setup`: what the app itself remembers from start to start, each a yes
//! or a no. `done` says whether a person went through the first start. The steps are
//! in `app/setup/`. The flow of the core (`lookout_setup_*`) asks again at each
//! start with no chart, and this app asks one time. `full` says whether the window
//! fills the screen, so a plotter on a boat comes back as it was. `bar` is a text: the
//! numbers that a person chose for the bar at the foot, or empty for those of the app.
//! `guests` is one text: what the person allows each plugin with a panel
//! (`app/guest.tcl`). `old ID` gives the settings that a plugin had with version 1 of the
//! interface, as JSON, or nothing. A plugin that moved takes them over one time.

const std = @import("std");
const ztcl = @import("ztcl");
const c_api = @import("../c.zig");
const command = @import("../command.zig");
const Chart = @import("../chart.zig").Chart;

pub const run = command.area("setup", .{ .done = done, .full = full, .bar = bar, .damaged = damaged, .guests = guests, .old = old });

const Flag = struct { name: [:0]const u8, on: bool = false };

/// Only the main thread.
var went_through: Flag = .{ .name = "done" };
var fills: Flag = .{ .name = "full" };
/// The names in the bar, with a comma between them.
const Names = [160:0]u8;
var chosen: Names = @splat(0);
/// The path of a damaged settings file that the core set aside. The store has it.
var aside: []const u8 = "";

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

/// The settings of version 1: the ID of a plugin and its JSON
const Old = struct { id: []const u8, json: []const u8 };
var olds: std.ArrayList(Old) = .empty;

/// Reads the settings of the last time, before the chart thread starts.
pub fn recall(ch: *Chart) void {
    aside = "";
    const s = ch.store orelse return;
    if (ch.api.store_text(s, c_api.store_setup, Text.name)) |t| allowed.set(std.mem.span(t));
    if (ch.api.store_aside(s)) |p| aside = std.mem.span(p);
    chosen = @splat(0);
    if (ch.api.store_text(s, c_api.store_setup, "bar")) |t| {
        const text = std.mem.span(t);
        if (text.len < chosen.len) @memcpy(chosen[0..text.len], text);
    }
    for ([_]*Flag{ &went_through, &fills }) |f| f.on = ch.api.store_flag(s, c_api.store_setup, f.name, 0) != 0;
    forget(ch);
    var n: usize = 0;
    const ids = ch.api.store_keys(s, c_api.store_plugins, &n) orelse return;
    for (ids[0..n]) |id| keepOld(ch, std.mem.span(id orelse continue), std.mem.span(ch.api.store_text(s, c_api.store_plugins, id.?) orelse continue)) catch return;
}

/// Another file of settings has other ones.
pub fn forget(ch: *Chart) void {
    for (olds.items) |o| {
        ch.gpa.free(o.id);
        ch.gpa.free(o.json);
    }
    olds.clearAndFree(ch.gpa);
}

fn keepOld(ch: *Chart, id: []const u8, json: []const u8) std.mem.Allocator.Error!void {
    const name = try ch.gpa.dupe(u8, id);
    errdefer ch.gpa.free(name);
    const text = try ch.gpa.dupe(u8, json);
    errdefer ch.gpa.free(text);
    try olds.append(ch.gpa, .{ .id = name, .json = text });
}

fn old(c: command.Call) ztcl.Error!ztcl.Value {
    try c.count(1, 1, "id");
    const id = try c.text(0);
    for (olds.items) |o| if (std.mem.eql(u8, o.id, id)) return .{ .str = try c.it.alloc().dupe(u8, o.json) };
    return seed(c, id);
}

/// The address that the app was started with, `LOOKOUT_NMEA=HOST:PORT`, is the first
/// connection of a boat that has none.
fn seed(c: command.Call, id: []const u8) ztcl.Error!ztcl.Value {
    if (!std.mem.endsWith(u8, id, ".nmea0183")) return .{ .str = "" };
    const text = std.mem.span(std.c.getenv("LOOKOUT_NMEA") orelse return .{ .str = "" });
    const colon = std.mem.findScalarLast(u8, text, ':') orelse return .{ .str = "" };
    const port = std.fmt.parseInt(u16, text[colon + 1 ..], 10) catch return .{ .str = "" };
    for (text[0..colon]) |x| if (!std.ascii.isAlphanumeric(x) and std.mem.findScalar(u8, ".-:[]_", x) == null) return .{ .str = "" };
    return .{ .str = try std.fmt.allocPrint(c.it.alloc(), "{{\"connections\":[{{\"id\":\"lookout-nmea\",\"name\":\"\",\"host\":\"{s}\",\"port\":{d},\"enabled\":true}}]}}", .{ text[0..colon], port }) };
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
