//! `lookout::mariner`: the settings of the chart display. `table` has each one
//! with its type, its limits, and its place in the struct of the core. A screen
//! builds its rows from `list` and `info`, so it writes down no limit itself.
//!
//! The app is the only one that changes them, so `get` has the new value at
//! once. A change goes to the chart and into the settings file together.

const std = @import("std");
const ztcl = @import("ztcl");
const c_api = @import("../c.zig");
const command = @import("../command.zig");
const Chart = @import("../chart.zig").Chart;
const Mariner = c_api.Mariner;
const Call = command.Call;
const Value = ztcl.Value;
const Result = ztcl.Error!Value;

pub const run = command.area("mariner", .{ .get = get, .set = set, .info = info, .list = list, .languages = languages, .color = color, .shown = shown, .boat = boat, .byhand = byhand, .depthplan = depthplan });

/// One foot in meters
const foot = 0.3048;
/// The highest contour and safety depth. The old app had 660 too.
const deepest = 660;

const Kind = union(enum) {
    /// A `bool`
    on,
    /// A number of the core that has a word for each value from 0
    choice: []const []const u8,
    /// Meters, from 0 to `deepest`
    depth,
    /// A factor from 1 to this one. 1 is the size of the symbol library, and S-52
    /// 3.1.5 forbids a smaller one. The highest is ours: above it, the text and the
    /// numbers of the depth run together.
    size: f64,
    category,
    language,
    date,
};

const Row = struct { name: []const u8, field: []const u8, kind: Kind };

/// In the order of the pages: Display, Depths, Text, Advanced.
const table = [_]Row{
    .{ .name = "scheme", .field = "scheme", .kind = .{ .choice = &.{ "day", "dusk", "night" } } },
    .{ .name = "category", .field = "display_base", .kind = .category },
    .{ .name = "far-out", .field = "ignore_scamin", .kind = .on },
    .{ .name = "simple-symbols", .field = "simplified_points", .kind = .on },
    .{ .name = "boundaries", .field = "boundary_style", .kind = .{ .choice = &.{ "symbolized", "plain" } } },
    .{ .name = "sectors", .field = "show_full_sector_lines", .kind = .on },
    .{ .name = "depth-unit", .field = "depth_unit", .kind = .{ .choice = &.{ "meters", "feet" } } },
    .{ .name = "shades", .field = "four_shade_water", .kind = .{ .choice = &.{ "2", "4" } } },
    .{ .name = "shallow-contour", .field = "shallow_contour", .kind = .depth },
    .{ .name = "safety-contour", .field = "safety_contour", .kind = .depth },
    .{ .name = "deep-contour", .field = "deep_contour", .kind = .depth },
    .{ .name = "safety-depth", .field = "safety_depth", .kind = .depth },
    .{ .name = "soundings", .field = "soundings", .kind = .{ .choice = &.{ "category", "on", "off" } } },
    .{ .name = "names", .field = "text_names", .kind = .on },
    .{ .name = "light-descriptions", .field = "show_light_descriptions", .kind = .on },
    .{ .name = "other-text", .field = "text_other", .kind = .on },
    .{ .name = "language", .field = "preferred_language", .kind = .language },
    .{ .name = "data-quality", .field = "data_quality", .kind = .on },
    .{ .name = "isolated-dangers", .field = "show_isolated_dangers_shallow", .kind = .on },
    .{ .name = "callouts", .field = "show_inform_callouts", .kind = .on },
    .{ .name = "meta-bounds", .field = "show_meta_bounds", .kind = .on },
    .{ .name = "overscale", .field = "show_overscale", .kind = .on },
    .{ .name = "size", .field = "size_scale", .kind = .{ .size = 2 } },
    .{ .name = "text-size", .field = "text_size_scale", .kind = .{ .size = 2 } },
    .{ .name = "sounding-size", .field = "sounding_size_scale", .kind = .{ .size = 1.5 } },
    .{ .name = "dates", .field = "date_dependent", .kind = .on },
    .{ .name = "mark-dates", .field = "highlight_date_dependent", .kind = .on },
    .{ .name = "date", .field = "date_view", .kind = .date },
};

const categories = [_][]const u8{ "base", "standard", "other" };

/// The settings of now. Null in a test, until a command needs them. Only the main thread.
var now: ?Mariner = null;

/// The draft of the boat and the water that a person wants under the keel, in
/// meters. 0 when nobody said it. Only the main thread.
var hull: [2]f64 = .{ 0, 0 };

/// The person chose the depths of now, and they do not come from the boat. It
/// is written with them. Only the main thread.
var own: bool = false;

fn current() *Mariner {
    if (now == null) now = start(command.app.chart, true);
    return &now.?;
}

/// The settings at the start: those of the file, or those of the core. A value
/// of the file that is not in its limits goes back to the one of the core.
/// Before a chart is open.
pub fn start(ch: *Chart, saved: bool) Mariner {
    var core: Mariner = .{};
    ch.api.mariner_defaults(&core);
    var m = core;
    if (!saved) return m;
    ch.api.store_read_mariner(ch.store orelse return m, &m);
    inline for (table) |r| {
        const p = &@field(m, r.field);
        const good = switch (r.kind) {
            .on, .category => true,
            .choice => |words| if (@TypeOf(p.*) == bool) true else p.* >= 0 and p.* < words.len,
            .depth => p.* >= 0 and p.* <= deepest,
            .size => |max| p.* >= 1 and p.* <= max,
            .language => isLanguage(std.mem.sliceTo(p, 0)),
            .date => isDate(std.mem.sliceTo(p, 0)),
        };
        if (!good) p.* = @field(core, r.field);
    }
    return m;
}

/// Copies the settings of the table from `from`. The rest of `to` belongs to
/// the core and the device, such as the pixels of a point.
pub fn copy(to: *Mariner, from: *const Mariner) void {
    inline for (table) |r| @field(to, r.field) = @field(from, r.field);
    to.display_standard = from.display_standard;
    to.display_other = from.display_other;
}

/// Reads the settings of the last time, before the chart thread starts. After
/// that the file belongs to that thread.
pub fn recall(ch: *Chart) void {
    now = start(ch, true);
    own = if (ch.api.store_text(ch.store orelse return, c_api.store_depths, "by")) |t| std.mem.eql(u8, std.mem.span(t), "hand") else false;
    const saved = std.mem.span(ch.api.store_text(ch.store orelse return, c_api.store_depths, "boat") orelse return);
    var words = std.mem.tokenizeScalar(u8, saved, ' ');
    var new: [2]f64 = undefined;
    for (&new) |*x| {
        x.* = std.fmt.parseFloat(f64, words.next() orelse return) catch return;
        if (!(x.* > 0 and x.* <= deepest)) return;
    }
    hull = new;
    ch.boat = new;
}

/// For a test, which starts with a new chart.
pub fn forget() void {
    now = null;
    hull = .{ 0, 0 };
    own = false;
}

// ---- The verbs ---------------------------------------------------------------

fn get(c: Call) Result {
    try c.count(0, 1, "?name?");
    if (c.args.len == 1) return value(c, current(), try find(c, 0));
    var out: [table.len * 2]Value = @splat(.empty);
    for (table, 0..) |r, i| {
        out[2 * i] = .{ .str = r.name };
        out[2 * i + 1] = try value(c, current(), i);
    }
    return ztcl.value.newList(c.it.alloc(), &out);
}

fn list(c: Call) Result {
    try c.count(0, 0, "");
    var out: [table.len]Value = @splat(.empty);
    for (table, &out) |r, *o| o.* = .{ .str = r.name };
    return ztcl.value.newList(c.it.alloc(), &out);
}

/// All or nothing: a wrong value changes none of them.
fn set(c: Call) Result {
    if (c.args.len == 0 or c.args.len % 2 != 0) try c.count(2, 2, "name value ?name value ...?");
    const new = try changed(c, 0);
    if (std.meta.eql(new, current().*)) return .empty;
    const hand = own or !sameDepths(&new, current());
    try command.app.chart.keep(apply, Change{ .mariner = new, .boat = .{ 0, 0 }, .hand = hand });
    own = hand;
    settle(new);
    return .empty;
}

/// The settings with the changes of the words from `first`
fn changed(c: Call, first: usize) ztcl.Error!Mariner {
    var new = current().*;
    var i = first;
    while (i < c.args.len) : (i += 2) try change(c, &new, try find(c, i), i + 1);
    return new;
}

fn sameDepths(a: *const Mariner, b: *const Mariner) bool {
    return a.safety_depth == b.safety_depth and a.shallow_contour == b.shallow_contour and
        a.safety_contour == b.safety_contour and a.deep_contour == b.deep_contour;
}

fn settle(new: Mariner) void {
    if (std.meta.eql(new, current().*)) return;
    now = new;
    command.app.answers.changed(.{ .LookoutMariner = true });
}

/// `type`, `value`, `default`, and the limits that the type has.
fn info(c: Call) Result {
    try c.count(1, 1, "name");
    const at = try find(c, 0);
    const core = start(command.app.chart, false);
    const type_name: []const u8 = switch (table[at].kind) {
        .on => "switch",
        .choice, .category, .language => "choice",
        .depth => "depth",
        .size => "size",
        .date => "date",
    };
    const base = [_]Value{
        .{ .str = "type" },    .{ .str = type_name },
        .{ .str = "value" },   try value(c, current(), at),
        .{ .str = "default" }, try value(c, &core, at),
    };
    const more: []const Value = switch (table[at].kind) {
        .on, .date => &.{},
        .choice => |words| &.{ .{ .str = "values" }, try strings(c, words) },
        .category => &.{ .{ .str = "values" }, try strings(c, &categories) },
        .language => &.{ .{ .str = "values" }, try languages(.{ .it = c.it, .area = c.area, .verb = c.verb, .args = &.{} }) },
        .depth => &.{
            .{ .str = "min" },  .{ .double = 0 },
            .{ .str = "max" },  .{ .double = deepest },
            .{ .str = "step" }, .{ .double = if (current().depth_unit == 1) foot else 1 },
        },
        .size => |max| &.{
            .{ .str = "min" },  .{ .double = 1 },
            .{ .str = "max" },  .{ .double = max },
            .{ .str = "step" }, .{ .double = 0.05 },
        },
    };
    return ztcl.value.newList(c.it.alloc(), try std.mem.concat(c.it.alloc(), Value, &.{ &base, more }));
}

/// The languages of the names on the open charts, with codes such as `zho`.
/// Only `und` means that the charts have one national name and do not say in
/// which language.
fn languages(c: Call) Result {
    try c.count(0, 0, "");
    const s = command.app.chart.read();
    var out: [s.languages.len]Value = @splat(.empty);
    for (s.languages[0..s.language_count], out[0..s.language_count]) |*code, *o|
        o.* = .{ .str = try c.it.alloc().dupe(u8, std.mem.sliceTo(code, 0)) };
    return ztcl.value.newList(c.it.alloc(), out[0..s.language_count]);
}

/// The colors of the picture that is up. After a change of `scheme` the chart
/// needs a moment for the new ones, and the app takes its own with them.
fn schemeShown() usize {
    const s = command.app.chart.read();
    return @intCast(std.math.clamp(if (s.ready) s.scheme else @as(c_int, @intCast(current().scheme)), 0, 2));
}

fn shown(c: Call) Result {
    try c.count(0, 0, "");
    return .{ .str = table[0].kind.choice[schemeShown()] };
}

/// A color of the chart as `#rrggbb`, in the scheme that is shown or in another
/// one.
fn color(c: Call) Result {
    try c.count(1, 2, "token ?scheme?");
    const schemes = table[0].kind.choice;
    const scheme: usize = if (c.args.len == 2) try word(c, 1, "scheme", schemes) else schemeShown();
    const token = try c.it.alloc().dupeSentinel(u8, try c.text(0), 0);
    var out: [4]f32 = @splat(0);
    if (command.app.chart.api.s52_color(token, @intCast(scheme), &out) == 0)
        return c.fail("ARGS", "no color \"{s}\" on the chart", .{token});
    var rgb: [3]u8 = undefined;
    for (&rgb, out[0..3]) |*b, x| b.* = @intFromFloat(@round(std.math.clamp(x, 0, 1) * 255));
    return .{ .str = try std.fmt.allocPrint(c.it.alloc(), "#{x:0>2}{x:0>2}{x:0>2}", .{ rgb[0], rgb[1], rgb[2] }) };
}

/// The draft and the clearance, or nothing. With two numbers it saves them, and
/// with settings behind them, such as the depths of `depthplan`, all of it in one
/// write. A program that ends at any moment leaves the boat with its own depths.
fn boat(c: Call) Result {
    if (c.args.len == 0) {
        if (hull[0] == 0) return .empty;
        return ztcl.value.newList(c.it.alloc(), &.{ .{ .double = hull[0] }, .{ .double = hull[1] } });
    }
    if (c.args.len % 2 != 0) try c.count(2, 2, "?draft clearance ?name value ...??");
    const new = try pair(c);
    const with = try changed(c, 2);
    const hand = own and c.args.len == 2;
    if (std.meta.eql(new, hull) and hand == own and std.meta.eql(with, current().*)) return .empty;
    try command.app.chart.keep(apply, Change{ .mariner = with, .boat = new, .hand = hand });
    hull = new;
    own = hand;
    settle(with);
    return .empty;
}

/// 1 when the person chose the depths, and they do not come from the boat
fn byhand(c: Call) Result {
    try c.count(0, 0, "");
    return .{ .int = @intFromBool(own) };
}

/// What a boat needs, in meters, and the picture of it. The core has the rules.
/// A draft of 0 stands for a small boat to start with.
fn depthplan(c: Call) Result {
    try c.count(3, 3, "draft clearance unit");
    const units = [_][]const u8{ "meters", "feet" };
    const size = [2]f64{ try number(c, 0, "draft", 0, deepest), try number(c, 1, "clearance", 0, deepest) };
    const api = command.app.chart.api;
    var p: c_api.DepthPlan = .{};
    api.depth_plan(size[0], size[1], @intCast(try word(c, 2, "unit", &units)), &p);
    var picture: c_api.DepthPreview = .{};
    api.depth_preview(&p, &picture);

    var lines: [picture.y.len]Value = @splat(.empty);
    for (&picture.y, &lines) |*y, *line| line.* = try doubles(c, y);
    var spots: [picture.spot_x.len]Value = @splat(.empty);
    for (&spots, 0..) |*spot, i| spot.* = try ztcl.value.newList(c.it.alloc(), &.{
        .{ .double = picture.spot_x[i] },
        .{ .double = picture.spot_y[i] },
        .{ .int = picture.spot_sounding[i] },
        .{ .int = @intFromBool(picture.spot_bold[i] != 0) },
    });
    // A unit with fewer choices than places has a 0 in the rest.
    var clearances: [p.clearances.len]f64 = undefined;
    var n: usize = 0;
    for (p.clearances) |x| if (x > 0) {
        clearances[n] = x * p.metres_per_unit;
        n += 1;
    };
    return ztcl.value.newList(c.it.alloc(), &.{
        .{ .str = "draft" },           .{ .double = p.draft_m },
        .{ .str = "clearance" },       .{ .double = p.clearance_m },
        .{ .str = "rounded" },         .{ .double = p.draft_rounded_m },
        .{ .str = "safety-depth" },    .{ .double = p.safety_depth_m },
        .{ .str = "shallow-contour" }, .{ .double = p.shallow_contour_m },
        .{ .str = "safety-contour" },  .{ .double = p.safety_contour_m },
        .{ .str = "deep-contour" },    .{ .double = p.deep_contour_m },
        .{ .str = "clearances" },      try doubles(c, clearances[0..n]),
        .{ .str = "max" },             .{ .double = p.draft_max * p.metres_per_unit },
        .{ .str = "lines" },           try ztcl.value.newList(c.it.alloc(), &lines),
        .{ .str = "spots" },           try ztcl.value.newList(c.it.alloc(), &spots),
    });
}

/// The first two words, each more than 0
fn pair(c: Call) ztcl.Error![2]f64 {
    var out: [2]f64 = undefined;
    for (&out, [_][]const u8{ "draft", "clearance" }, 0..) |*x, name, i| {
        x.* = try number(c, i, name, 0, deepest);
        if (x.* == 0) return c.fail("NUMBER", "bad {s} \"{s}\": must be more than 0", .{ name, try c.text(i) });
    }
    return out;
}

fn doubles(c: Call, items: []const f64) Result {
    const out = try c.it.alloc().alloc(Value, items.len);
    for (items, out) |x, *o| o.* = .{ .double = x };
    return ztcl.value.newList(c.it.alloc(), out);
}

// ---- One setting -------------------------------------------------------------

/// The place in `table` of the name in word `i`.
fn find(c: Call, i: usize) ztcl.Error!usize {
    const name = try c.text(i);
    for (table, 0..) |r, at| if (std.mem.eql(u8, r.name, name)) return at;
    return c.fail("ARGS", "unknown setting \"{s}\": see \"lookout::mariner list\"", .{name});
}

fn value(c: Call, m: *const Mariner, at: usize) Result {
    switch (at) {
        inline 0...table.len - 1 => |i| {
            const r = table[i];
            const x = @field(m, r.field);
            return switch (r.kind) {
                .on => .{ .int = @intFromBool(x) },
                .choice => |words| .{ .str = words[if (@TypeOf(x) == bool) @intFromBool(x) else @intCast(x)] },
                .depth, .size => .{ .double = x },
                .category => .{ .str = categories[if (m.display_other) 2 else if (m.display_standard) 1 else 0] },
                .language, .date => .{ .str = try c.it.alloc().dupe(u8, std.mem.sliceTo(&x, 0)) },
            };
        },
        else => unreachable,
    }
}

/// Puts word `i` into the setting `at` of `m`.
fn change(c: Call, m: *Mariner, at: usize, i: usize) ztcl.Error!void {
    switch (at) {
        inline 0...table.len - 1 => |k| {
            const r = table[k];
            const p = &@field(m, r.field);
            const T = @TypeOf(p.*);
            switch (r.kind) {
                .on => p.* = try c.boolean(i),
                .choice => |words| {
                    const n = try word(c, i, r.name, words);
                    p.* = if (T == bool) n == 1 else @intCast(n);
                },
                .depth => p.* = try number(c, i, r.name, 0, deepest),
                .size => |max| p.* = try number(c, i, r.name, 1, max),
                .category => {
                    const n = try word(c, i, r.name, &categories);
                    m.display_base = true;
                    m.display_standard = n >= 1;
                    m.display_other = n == 2;
                },
                .language => {
                    const t = try c.text(i);
                    if (!isLanguage(t)) return c.fail("ARGS", "bad language \"{s}\": must be a code of three letters, or empty", .{t});
                    p.* = @splat(0);
                    @memcpy(p[0..t.len], t);
                },
                .date => {
                    const t = try c.text(i);
                    if (!isDate(t)) return c.fail("ARGS", "bad date \"{s}\": must be YYYYMMDD, or empty for today", .{t});
                    p.* = @splat(0);
                    @memcpy(p[0..t.len], t);
                },
            }
        },
        else => unreachable,
    }
}

fn word(c: Call, i: usize, name: []const u8, words: []const []const u8) ztcl.Error!usize {
    const t = try c.text(i);
    for (words, 0..) |w, n| if (std.mem.eql(u8, w, t)) return n;
    return c.fail("ARGS", "bad {s} \"{s}\": must be one of {s}", .{ name, t, try std.mem.join(c.it.alloc(), ", ", words) });
}

fn number(c: Call, i: usize, name: []const u8, min: f64, max: f64) ztcl.Error!f64 {
    const x = try c.number(i);
    if (x < min or x > max) return c.fail("NUMBER", "bad {s} \"{s}\": must be from {d} to {d}", .{ name, try c.text(i), min, max });
    return x;
}

fn strings(c: Call, words: []const []const u8) Result {
    const out = try c.it.alloc().alloc(Value, words.len);
    for (words, out) |w, *o| o.* = .{ .str = w };
    return ztcl.value.newList(c.it.alloc(), out);
}

fn isLanguage(t: []const u8) bool {
    if (t.len != 0 and t.len != 3) return false;
    for (t) |x| if (!std.ascii.isLower(x)) return false;
    return true;
}

/// A day that is in the calendar, or empty.
fn isDate(t: []const u8) bool {
    if (t.len == 0) return true;
    if (t.len != 8) return false;
    for (t) |x| if (!std.ascii.isDigit(x)) return false;
    const year = std.fmt.parseInt(std.time.epoch.Year, t[0..4], 10) catch return false;
    const month = std.fmt.parseInt(u4, t[4..6], 10) catch return false;
    const day = std.fmt.parseInt(u8, t[6..8], 10) catch return false;
    return month >= 1 and month <= 12 and day >= 1 and day <= std.time.epoch.getDaysInMonth(year, @fromBackingInt(@intCast(month)));
}

// ---- Jobs, on the chart thread -------------------------------------------------

/// What goes into the file in one write. A boat of 0 stays as it is there.
const Change = struct { mariner: Mariner, boat: [2]f64, hand: bool };

fn apply(x: *Chart, new: Change) void {
    x.mariner = new.mariner;
    if (new.boat[0] != 0) x.boat = new.boat;
    x.showMariner();
    const store = x.store orelse return;
    if (new.boat[0] != 0) {
        var text: [64]u8 = undefined;
        const line = std.fmt.bufPrintSentinel(&text, "{d} {d}", .{ new.boat[0], new.boat[1] }, 0) catch return;
        x.api.store_set_text(store, c_api.store_depths, "boat", line);
    }
    x.api.store_set_text(store, c_api.store_depths, "by", if (new.hand) "hand" else "boat");
    x.api.store_write_mariner(store, &new.mariner);
    // All of it goes into the file together, or nothing.
    x.api.store_flush(store);
}
