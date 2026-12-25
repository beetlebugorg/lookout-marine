//! `lookout::plugin`: the plugins and their settings. All verbs are questions.
//!
//! The boat's numbers come from a plugin, so this is also how a person says
//! where they come from, for example a Signal K server on this device:
//!
//!     lookout::plugin config org.beetlebug.signalk {
//!         servers {{id local host localhost port 3000 websocket 1 enabled 1}}
//!     } -command saved
//!
//! A plugin of somebody else comes as a `.lkplug` file. `inspect` says what it
//! may do and installs nothing, so a page can ask the person before `install`.
//!
//! A plugin declares its settings, so the app knows no plugin by name. A change
//! works at once, and goes into the settings file.

const std = @import("std");
const ztcl = @import("ztcl");
const chart = @import("../chart.zig");
const command = @import("../command.zig");
const core = @import("../c.zig");
const Chart = chart.Chart;
const Data = chart.Data;
const Call = command.Call;
const Result = ztcl.Error!ztcl.Value;
const Allocator = std.mem.Allocator;

pub const run = command.area("plugin", .{
    .list = list,
    .config = config,
    .inspect = inspect,
    .install = install,
    .uninstall = uninstall,
    .grant = grant,
    .open = open,
});

const Command = struct { command: []const u8 = "" };

fn list(c: Call) Result {
    try c.count(2, 2, "-command cmd");
    const o = try c.options(0, Command);
    try command.app.chart.ask(o.command, listJob, {});
    return .empty;
}

fn config(c: Call) Result {
    const words = "id ?dict? -command cmd";
    try c.count(3, 4, words);
    const id = try c.it.alloc().dupeSentinel(u8, try c.text(0), 0);
    const o = try c.options(c.args.len - 2, Command);
    if (c.args.len == 3) {
        try command.app.chart.ask(o.command, getJob, id);
    } else {
        const new = try pairs(c, c.args[1]) orelse
            return c.fail("ARGS", "expected a dict of settings but got \"{s}\"", .{try c.text(1)});
        try command.app.chart.askAndKeep(o.command, setJob, Change{ .id = id, .new = new });
    }
    return .empty;
}

/// A verb with one word, a path or an id.
fn one(c: Call, comptime words: []const u8, comptime job: anytype) Result {
    try c.count(3, 3, words ++ " -command cmd");
    const word1 = try c.it.alloc().dupeSentinel(u8, try c.text(0), 0);
    const o = try c.options(1, Command);
    try command.app.chart.ask(o.command, job, word1);
    return .empty;
}

fn inspect(c: Call) Result {
    return one(c, "path", inspectJob);
}

fn install(c: Call) Result {
    return one(c, "path", installJob);
}

fn uninstall(c: Call) Result {
    return one(c, "id", uninstallJob);
}

fn open(c: Call) Result {
    return one(c, "path", openJob);
}

const Grant = struct { id: [:0]const u8, right: [:0]const u8, on: bool };

fn grant(c: Call) Result {
    try c.count(5, 5, "id right bool -command cmd");
    const a = c.it.alloc();
    const on = ztcl.expr.truthy(c.it, c.args[2]) catch
        return c.fail("ARGS", "expected a boolean but got \"{s}\"", .{try c.text(2)});
    const job: Grant = .{ .id = try a.dupeSentinel(u8, try c.text(0), 0), .right = try a.dupeSentinel(u8, try c.text(1), 0), .on = on };
    const o = try c.options(3, Command);
    try command.app.chart.askAndKeep(o.command, grantJob, job);
    return .empty;
}

/// A value of the script. Only the plugin knows its type, and only the chart
/// thread can ask, so this has each way to read it.
const Word = struct { text: []const u8, number: ?f64, on: ?bool };
const Cell = struct { key: []const u8, value: Word };
const Pair = struct { key: []const u8, value: Word, rows: ?[]const []const Cell };
const Change = struct { id: [:0]const u8, new: []const Pair };

fn word(c: Call, v: ztcl.Value) ztcl.Error!Word {
    const n: ?f64 = if (ztcl.expr.numberOf(c.it, v) catch null) |_| (c.toNumber(v) catch null) else null;
    return .{ .text = try c.it.str(v), .number = n, .on = ztcl.expr.truthy(c.it, v) catch null };
}

/// The keys and the values of a dict, or null when it is none.
fn split(c: Call, v: ztcl.Value) ztcl.Error!?[]const ztcl.Value {
    const all = c.it.list(v) catch return null;
    return if (all.len % 2 == 0) all else null;
}

fn pairs(c: Call, v: ztcl.Value) ztcl.Error!?[]const Pair {
    const all = try split(c, v) orelse return null;
    const out = try c.it.alloc().alloc(Pair, all.len / 2);
    for (out, 0..) |*p, i| p.* = .{
        .key = try c.it.str(all[2 * i]),
        .value = try word(c, all[2 * i + 1]),
        .rows = try rows(c, all[2 * i + 1]),
    };
    return out;
}

/// The items of a list setting: a list of dicts.
fn rows(c: Call, v: ztcl.Value) ztcl.Error!?[]const []const Cell {
    const all = c.it.list(v) catch return null;
    const out = try c.it.alloc().alloc([]const Cell, all.len);
    for (all, out) |row, *o| {
        const words = try split(c, row) orelse return null;
        const cells = try c.it.alloc().alloc(Cell, words.len / 2);
        for (cells, 0..) |*x, i| x.* = .{ .key = try c.it.str(words[2 * i]), .value = try word(c, words[2 * i + 1]) };
        o.* = cells;
    }
    return out;
}

// ---- Jobs, on the chart thread -------------------------------------------------

fn slice(comptime T: type, p: core.List(T), n: usize) []const *const T {
    return if (p) |x| x[0..n] else &.{};
}

fn listJob(x: *Chart, a: Allocator, _: void) chart.Failure!Data {
    // Null with no plugins.
    const all = x.api.plugins_read(try x.handle()) orelse return .{ .list = &.{} };
    defer x.api.plugins_free(all);
    var n: usize = 0;
    const found = slice(core.Plugin, x.api.plugins_all(all, &n), n);
    const out = try a.alloc(Data, found.len);
    for (found, out) |p, *o| {
        const s = try status(a, p.status);
        const parts = try a.alloc(Data, s.items.len);
        for (s.items, parts) |i, *d| d.* = .{ .dict = try a.dupe(Data.Field, &.{
            .{ "id", .{ .text = i.id } },
            .{ "state", .{ .text = i.state } },
            .{ "detail", .{ .text = i.detail } },
        }) };
        o.* = .{ .dict = try a.dupe(Data.Field, &.{
            .{ "id", try Chart.text(a, p.id) },
            .{ "name", try Chart.text(a, p.name) },
            .{ "version", try Chart.text(a, p.version) },
            .{ "origin", .{ .text = switch (p.origin) {
                0 => "bundled",
                1 => "installed",
                else => "developer",
            } } },
            .{ "live", flag(p.live != 0) },
            .{ "state", .{ .text = s.state } },
            .{ "detail", .{ .text = s.detail } },
            .{ "items", .{ .list = parts } },
            .{ "rights", try rights(x, a, p) },
            .{ "settings", try settings(x, a, p) },
        }) };
    }
    return .{ .list = out };
}

const Status = struct {
    state: []const u8 = "",
    detail: []const u8 = "",
    /// One for each item of a list setting, for example for each server.
    items: []const struct { id: []const u8 = "", state: []const u8 = "", detail: []const u8 = "" } = &.{},
};

/// The status of a plugin is `{"state":"running","detail":"1 of 1 connected",
/// "items":[{"id":"local","state":"connected","detail":"5 deltas/s"}]}`.
fn status(a: Allocator, t: core.Text) Allocator.Error!Status {
    const json = std.mem.span(t orelse return .{});
    return std.json.parseFromSliceLeaky(Status, a, json, .{ .ignore_unknown_fields = true, .allocate = .alloc_always }) catch |e| switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        // A plugin can write any text.
        else => .{ .detail = try a.dupe(u8, json) },
    };
}

/// What the plugin asks for, in the words of the core, and if the person lets it.
fn rights(x: *Chart, a: Allocator, p: *const core.Plugin) Allocator.Error!Data {
    var n: usize = 0;
    const all = slice(core.Right, x.api.plugin_rights(p, &n), n);
    const out = try a.alloc(Data, all.len);
    for (all, out) |r, *o| {
        var count: usize = 0;
        const names: []const core.Text = if (x.api.right_allows(r, &count)) |t| t[0..count] else &.{};
        const only = try a.alloc(Data, names.len);
        for (names, only) |t, *d| d.* = try Chart.text(a, t);
        o.* = .{ .dict = try a.dupe(Data.Field, &.{
            .{ "id", try Chart.text(a, r.name) },
            .{ "about", try Chart.text(a, r.sentence) },
            .{ "on", flag(r.granted != 0) },
            .{ "only", .{ .list = only } },
        }) };
    }
    return .{ .list = out };
}

fn flag(on: bool) Data {
    return .{ .int = @intFromBool(on) };
}

const sections = [_][]const u8{ "display", "depths", "text", "charts", "vessels", "alarms", "connections", "advanced" };

fn settings(x: *Chart, a: Allocator, p: *const core.Plugin) Allocator.Error!Data {
    var n: usize = 0;
    const all = slice(core.Setting, x.api.plugin_settings(p, &n), n);
    const out = try a.alloc(Data, all.len);
    for (all, out) |s, *o| {
        var f: std.ArrayList(Data.Field) = .empty;
        try head(&f, a, s);
        const i = std.math.cast(usize, s.section) orelse sections.len;
        try f.append(a, .{ "section", .{ .text = sections[@min(i, sections.len - 1)] } });
        try f.append(a, .{ "group", try Chart.text(a, s.group) });
        if (s.kind == .list) {
            var count: usize = 0;
            const fields = slice(core.Setting, x.api.setting_fields(s, &count), count);
            const shape = try a.alloc(Data, fields.len);
            for (fields, shape) |g, *d| {
                var part: std.ArrayList(Data.Field) = .empty;
                try head(&part, a, g);
                d.* = .{ .dict = part.items };
            }
            try f.appendSlice(a, &.{
                .{ "fields", .{ .list = shape } },
                .{ "value", try items(x, a, s) },
                .{ "max", .{ .int = @intCast(s.max_items) } },
                .{ "add", try Chart.text(a, s.add_label) },
                .{ "empty", try Chart.text(a, s.empty) },
                .{ "footer", try Chart.text(a, s.footer) },
                .{ "switch", try Chart.text(a, s.switch_key) },
                .{ "services", try services(x, a, s) },
            });
        } else try f.append(a, .{ "value", number(s.kind, s.value) });
        o.* = .{ .dict = f.items };
    }
    return .{ .list = out };
}

/// What to look for on the network of the boat, and the values that an item has
/// when it comes from there.
fn services(x: *Chart, a: Allocator, s: *const core.Setting) Allocator.Error!Data {
    var n: usize = 0;
    const all = slice(core.Service, x.api.setting_services(s, &n), n);
    const out = try a.alloc(Data, all.len);
    for (all, out) |v, *o| {
        var count: usize = 0;
        const values = slice(core.ItemValue, x.api.service_values(v, &count), count);
        const f = try a.alloc(Data.Field, values.len);
        for (values, f) |y, *d| d.* = try field(a, y);
        o.* = .{ .dict = try a.dupe(Data.Field, &.{ .{ "type", try Chart.text(a, v.type) }, .{ "values", .{ .dict = f } } }) };
    }
    return .{ .list = out };
}

fn field(a: Allocator, v: *const core.ItemValue) Allocator.Error!Data.Field {
    return .{
        try a.dupe(u8, std.mem.span(v.key orelse "")),
        if (v.kind == .text) try Chart.text(a, v.text) else number(v.kind, v.number),
    };
}

/// What a setting and a field of an item both have.
fn head(f: *std.ArrayList(Data.Field), a: Allocator, s: *const core.Setting) Allocator.Error!void {
    try f.appendSlice(a, &.{
        .{ "key", try Chart.text(a, s.key) },
        .{ "label", try Chart.text(a, s.label) },
        .{ "about", try Chart.text(a, s.desc) },
        .{
            "kind",
            .{
                .text = switch (s.kind) {
                    .number => "number",
                    .toggle => "toggle",
                    .text => "text",
                    .list => "list",
                    // The app cannot show one that it does not know.
                    _ => "unknown",
                },
            },
        },
    });
    switch (s.kind) {
        .number => try f.appendSlice(a, &.{
            .{ "unit", try Chart.text(a, s.unit) },
            .{ "min", number(.number, s.min) },
            .{ "max", number(.number, s.max) },
            .{ "default", number(.number, s.default_number) },
        }),
        .toggle => try f.append(a, .{ "default", number(.toggle, s.default_number) }),
        .text => try f.appendSlice(a, &.{
            .{ "default", try Chart.text(a, s.default_text) },
            .{ "placeholder", try Chart.text(a, s.placeholder) },
            .{ "optional", flag(s.optional != 0) },
        }),
        else => {},
    }
}

/// A port is `3000` and not `3000.0`.
fn number(kind: core.SettingKind, v: f64) Data {
    if (kind == .toggle) return flag(v != 0);
    if (v == @trunc(v) and @abs(v) < 1e15) return .{ .int = @trunc(v) };
    return .{ .number = v };
}

/// The items of a list setting, as `config` takes them.
fn items(x: *Chart, a: Allocator, s: *const core.Setting) Allocator.Error!Data {
    var n: usize = 0;
    const all = slice(core.Item, x.api.setting_items(s, &n), n);
    const out = try a.alloc(Data, all.len);
    for (all, out) |item, *o| {
        var count: usize = 0;
        const values = slice(core.ItemValue, x.api.item_values(item, &count), count);
        const f = try a.alloc(Data.Field, values.len + 1);
        f[0] = .{ "id", try Chart.text(a, item.id) };
        for (values, f[1..]) |v, *y| y.* = try field(a, v);
        o.* = .{ .dict = f };
    }
    return .{ .list = out };
}

fn getJob(x: *Chart, a: Allocator, id: [:0]const u8) chart.Failure!Data {
    const all = x.api.plugins_read(try x.handle()) orelse return x.fail(unknown);
    defer x.api.plugins_free(all);
    const p = x.api.plugins_find(all, id) orelse return x.fail(unknown);
    var n: usize = 0;
    const found = slice(core.Setting, x.api.plugin_settings(p, &n), n);
    const out = try a.alloc(Data.Field, found.len);
    for (found, out) |s, *o| o.* = .{
        try a.dupe(u8, std.mem.span(s.key orelse "")),
        if (s.kind == .list) try items(x, a, s) else number(s.kind, s.value),
    };
    return .{ .dict = out };
}

const unknown = "there is no such plugin";

/// What the core says about a file. `error` is there when it refuses the file.
const Package = struct {
    @"error": ?[]const u8 = null,
    id: []const u8 = "",
    name: []const u8 = "",
    version: []const u8 = "",
    sentences: []const []const u8 = &.{},
    installed: ?struct {
        version: []const u8 = "",
        origin: []const u8 = "",
        adds: []const []const u8 = &.{},
        off: []const []const u8 = &.{},
        drops: []const []const u8 = &.{},
        downgrade: bool = false,
    } = null,
};

fn read(x: *Chart, a: Allocator, path: [:0]const u8) chart.Failure!Package {
    var n: usize = 0;
    const json = x.api.plugin_inspect(try x.handle(), path, &n) orelse return x.fail("this app has no plugins");
    const p = std.json.parseFromSliceLeaky(Package, a, json[0..n], .{ .ignore_unknown_fields = true, .allocate = .alloc_always }) catch |e| return switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        else => x.fail("the file is not a plugin"),
    };
    return if (p.@"error") |why| x.fail(why) else p;
}

fn texts(a: Allocator, all: []const []const u8) Allocator.Error!Data {
    const out = try a.alloc(Data, all.len);
    for (all, out) |t, *d| d.* = .{ .text = t };
    return .{ .list = out };
}

fn inspectJob(x: *Chart, a: Allocator, path: [:0]const u8) chart.Failure!Data {
    const p = try read(x, a, path);
    var f: std.ArrayList(Data.Field) = .empty;
    try f.appendSlice(a, &.{
        .{ "id", .{ .text = p.id } },
        .{ "name", .{ .text = p.name } },
        .{ "version", .{ .text = p.version } },
        .{ "rights", try texts(a, p.sentences) },
    });
    if (p.installed) |old| try f.append(a, .{ "installed", .{ .dict = try a.dupe(Data.Field, &.{
        .{ "version", .{ .text = old.version } },
        .{ "origin", .{ .text = old.origin } },
        .{ "adds", try texts(a, old.adds) },
        .{ "off", try texts(a, old.off) },
        .{ "drops", try texts(a, old.drops) },
        .{ "older", flag(old.downgrade) },
    }) } });
    return .{ .dict = f.items };
}

fn installJob(x: *Chart, a: Allocator, path: [:0]const u8) chart.Failure!Data {
    const h = try x.handle();
    const p = try read(x, a, path);
    // The settings of the person, for a plugin that was here before. It starts
    // with them, so they go first.
    x.restorePlugin(h, try a.dupeSentinel(u8, p.id, 0));
    if (x.api.plugin_install(h, path)) |why| return x.fail(try a.dupe(u8, std.mem.span(why)));
    x.answers.changed(.{ .LookoutPlugins = true });
    return .{ .text = p.id };
}

fn uninstallJob(x: *Chart, _: Allocator, id: [:0]const u8) chart.Failure!Data {
    const h = try x.handle();
    if (x.api.plugin_uninstall(h, id) != 0) return x.fail("only a plugin that a person installed can go");
    x.answers.changed(.{ .LookoutPlugins = true });
    return .none;
}

/// Gives the file to the plugin that reads its kind: 1 when one took it, and 0
/// when none does, for example for a chart.
fn openJob(x: *Chart, _: Allocator, path: [:0]const u8) chart.Failure!Data {
    // With no chart open no plugin runs, so none can read it.
    const h = x.h orelse return flag(false);
    return switch (x.api.open_file(h, path)) {
        0 => flag(false),
        1 => flag(true),
        else => x.fail("two plugins read this kind of file, or the file can not be read"),
    };
}

fn grantJob(x: *Chart, _: Allocator, g: Grant) chart.Failure!Data {
    const h = try x.handle();
    if (x.api.plugin_grant(h, g.id, g.right, @intFromBool(g.on)) != 0) return x.fail("there is no plugin that asks for this right");
    x.answers.changed(.{ .LookoutPlugins = true });
    return .none;
}

fn setJob(x: *Chart, a: Allocator, change: Change) chart.Failure!Data {
    const h = try x.handle();
    const json = try write(x, a, h, change);
    if (x.api.config_set(h, change.id, json) != 0) return x.fail("the plugin did not take the settings");
    x.answers.changed(.{ .LookoutPlugins = true });
    // The core gives the whole config, with each value in its range.
    if (x.store) |store| {
        var n: usize = 0;
        if (x.api.config_get(h, change.id, &n)) |all| {
            x.api.store_set_text(store, core.store_plugins, change.id, try a.dupeSentinel(u8, all[0..n], 0));
            // A person who switches the device off keeps the settings.
            x.api.store_flush(store);
        }
    }
    return getJob(x, a, change.id);
}

/// The settings as the JSON of the core, with the type that the plugin says.
fn write(x: *Chart, a: Allocator, h: *core.Handle, change: Change) chart.Failure![:0]const u8 {
    const all = x.api.plugins_read(h) orelse return x.fail(unknown);
    defer x.api.plugins_free(all);
    const p = x.api.plugins_find(all, change.id) orelse return x.fail(unknown);
    var n: usize = 0;
    const known = slice(core.Setting, x.api.plugin_settings(p, &n), n);

    var out: std.Io.Writer.Allocating = .init(a);
    var j: std.json.Stringify = .{ .writer = &out.writer };
    write1(x, a, &j, known, change.new) catch |e| return switch (e) {
        error.WriteFailed => error.OutOfMemory,
        else => |other| other,
    };
    return a.dupeSentinel(u8, out.written(), 0);
}

const WriteError = chart.Failure || std.Io.Writer.Error;

fn write1(x: *Chart, a: Allocator, j: *std.json.Stringify, known: []const *const core.Setting, new: []const Pair) WriteError!void {
    try j.beginObject();
    for (new) |p| {
        const s = find(known, p.key) orelse return x.fail(try std.fmt.allocPrint(a, "the plugin has no setting \"{s}\"", .{p.key}));
        try j.objectField(p.key);
        if (s.kind != .list) {
            try writeWord(x, a, j, s, p.key, p.value);
            continue;
        }
        const list_rows = p.rows orelse return x.fail(try std.fmt.allocPrint(a, "\"{s}\" must be a list of dicts", .{p.key}));
        // The core drops the rest with no word.
        if (s.max_items > 0 and list_rows.len > s.max_items)
            return x.fail(try std.fmt.allocPrint(a, "\"{s}\" has room for {d}", .{ p.key, s.max_items }));
        var n: usize = 0;
        const fields = slice(core.Setting, x.api.setting_fields(s, &n), n);
        try j.beginArray();
        for (list_rows) |row| {
            try j.beginObject();
            for (row) |cell| {
                const id = std.mem.eql(u8, cell.key, "id");
                const f = if (id) null else find(fields, cell.key) orelse
                    return x.fail(try std.fmt.allocPrint(a, "\"{s}\" has no field \"{s}\"", .{ p.key, cell.key }));
                try j.objectField(cell.key);
                if (f) |g| try writeWord(x, a, j, g, cell.key, cell.value) else try j.write(cell.value.text);
            }
            try j.endObject();
        }
        try j.endArray();
    }
    try j.endObject();
}

fn find(all: []const *const core.Setting, key: []const u8) ?*const core.Setting {
    for (all) |s| if (std.mem.eql(u8, std.mem.span(s.key orelse continue), key)) return s;
    return null;
}

fn writeWord(x: *Chart, a: Allocator, j: *std.json.Stringify, s: *const core.Setting, key: []const u8, w: Word) WriteError!void {
    switch (s.kind) {
        .number => {
            const v = w.number orelse return x.fail(try std.fmt.allocPrint(a, "\"{s}\" must be a number", .{key}));
            // The core moves it into the range with no word, and a port that
            // is not the one of the person never connects.
            if (v < s.min or v > s.max)
                return x.fail(try std.fmt.allocPrint(a, "\"{s}\" must be from {d} to {d}", .{ key, s.min, s.max }));
            try j.write(v);
        },
        .toggle => try j.write(w.on orelse return x.fail(try std.fmt.allocPrint(a, "\"{s}\" must be on or off", .{key}))),
        else => {
            if (s.max_text > 0 and w.text.len > s.max_text)
                return x.fail(try std.fmt.allocPrint(a, "\"{s}\" is longer than {d} bytes", .{ key, s.max_text }));
            try j.write(w.text);
        },
    }
}
