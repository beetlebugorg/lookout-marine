//! The module that runs a plugin written in Tcl. Lookout ships it, and it is the same for
//! each such plugin: it asks the host for main.tcl and runs it. So the sandbox, the rights,
//! and the limits are those of each other plugin.
//!
//! Each function of `lookout.wit` and `tk.wit` is a command here: `lookout::layer-line`,
//! `tk::label`. They come from the Zig modules that ../lookout.tcl writes, so a new
//! function needs no line in this file.

const std = @import("std");
const ztcl = @import("ztcl");
const boat = @import("boat");
const tk = @import("tk");
const Value = ztcl.Value;
const Interp = ztcl.Interp;
const Error = ztcl.interp.Error;
const Cmd = ztcl.interp.Cmd;
const gpa = std.heap.wasm_allocator;

var it: Interp = undefined;
/// The script of each callback. Its number is the place in the list, and one more, so the
/// same script has the same number, and a timer that starts again takes no new room.
var scripts: std.StringArrayHashMapUnmanaged(void) = .empty;

export fn work_init() void {
    start("work");
}
export fn app_init() void {
    start("panel");
}
export fn app_event(callback: i32) void {
    run(scripts.keys()[@intCast(callback - 1)]);
}

fn start(part: []const u8) void {
    it.init(gpa) catch @panic("no memory");
    it.output = .{ .ctx = null, .write = say };
    it.mem_limit = 32 << 20;
    // The stack of the module has 1 MB.
    it.max_native = 512 << 10;
    commands("lookout", boat, "") catch @panic("no memory");
    if (std.mem.eql(u8, part, "panel")) commands("tk", tk, "") catch @panic("no memory");
    run(@embedFile("lookout.tcl"));
    // A connection belongs to the part that always runs.
    if (std.mem.eql(u8, part, "work")) run(@embedFile("links.tcl"));
    run(boat.script(gpa.alloc(u8, 1 << 20) catch @panic("no memory")));
    run(if (std.mem.eql(u8, part, "panel")) "lookout::Start panel" else "lookout::Start work");
}

/// An error that the plugin did not catch ends this part of it. The app then says that it
/// had a fault, and starts it again, as for each other plugin.
fn run(text: []const u8) void {
    _ = it.eval(text) catch |e| {
        boat.log(if (e == error.TclError) it.str(it.last_info) catch "out of memory" else @errorName(e));
        @trap();
    };
    it.collect();
}

fn say(_: ?*anyopaque, bytes: []const u8) void {
    const line = std.mem.trimEnd(u8, bytes, "\n");
    if (line.len > 0) boat.log(line);
}

/// A command for each function of the module `from`.
fn commands(comptime space: []const u8, comptime from: type, comptime _: []const u8) !void {
    @setEvalBranchQuota(1_000_000);
    inline for (@typeInfo(from).@"struct".decl_names) |name| {
        const f = @field(from, name);
        if (@typeInfo(@TypeOf(f)) == .@"fn") {
            try it.register(space ++ "::" ++ comptime kebab(name), Wrap(f, space ++ "::" ++ kebab(name)).call);
        }
    }
}

/// layerLine -> layer-line
fn kebab(comptime name: []const u8) []const u8 {
    comptime {
        var out: []const u8 = "";
        for (name) |ch| out = out ++ if (std.ascii.isUpper(ch)) &[_]u8{ '-', std.ascii.toLower(ch) } else &[_]u8{ch};
        return out;
    }
}

/// The room for a list or a text that the host gives back: one list of all ships of a
/// busy harbor has 13 numbers for each
var room: [1 << 16]f64 = undefined;

fn Wrap(comptime f: anytype, comptime name: []const u8) type {
    const info = @typeInfo(@TypeOf(f)).@"fn";
    const types = info.param_types;
    const last = if (types.len > 0) types[types.len - 1].? else void;
    // The last one is the room for the result.
    const gives = last == []u8 or last == []f64;
    const n = types.len - @intFromBool(gives);
    return struct {
        fn call(i: *Interp, argv: []const Value, _: ?*Cmd) Error!Value {
            if (argv.len != n + 1) return i.fail("wrong # args: {s} takes {d}, and it got {d}", .{ name, n, argv.len - 1 });
            var args: std.meta.ArgsTuple(@TypeOf(f)) = undefined;
            inline for (0..n) |k| args[k] = try take(i, types[k].?, argv[k + 1], name);
            if (gives) args[n] = if (last == []f64) &room else std.mem.sliceAsBytes(&room);
            return give(i, @call(.auto, f, args));
        }
    };
}

fn take(i: *Interp, comptime T: type, v: Value, comptime name: []const u8) Error!T {
    switch (T) {
        f64 => {
            const d = v.asNumber() orelse return i.fail("{s}: expected a number but got \"{s}\"", .{ name, try i.str(v) });
            return if (d == .int) @floatFromInt(d.int) else d.double;
        },
        i32 => return std.math.cast(i32, v.asInt() orelse return i.fail("{s}: expected an integer but got \"{s}\"", .{ name, try i.str(v) })) orelse i.fail("{s}: the integer is too large", .{name}),
        u32 => return std.math.cast(u32, v.asInt() orelse return i.fail("{s}: expected an integer but got \"{s}\"", .{ name, try i.str(v) })) orelse i.fail("{s}: the integer is too large", .{name}),
        bool => return if (v.asInt()) |x| x != 0 else i.fail("{s}: expected 0 or 1 but got \"{s}\"", .{ name, try i.str(v) }),
        []const u8 => return i.str(v),
        []const []const u8 => {
            const all = v.asList(i.alloc()) catch return i.fail("{s}: expected a list", .{name});
            const out = try i.alloc().alloc([]const u8, all.len);
            for (out, all) |*o, a| o.* = try i.str(a);
            return out;
        },
        []const f64 => {
            const all = v.asList(i.alloc()) catch return i.fail("{s}: expected a list", .{name});
            const out = try i.alloc().alloc(f64, all.len);
            for (out, all) |*o, a| o.* = try take(i, f64, a, name);
            return out;
        },
        boat.Callback => {
            const text = try i.str(v);
            const at = try scripts.getOrPut(gpa, text);
            if (!at.found_existing) at.key_ptr.* = try gpa.dupe(u8, text);
            return @ptrFromInt(at.index + 1);
        },
        else => {
            const e = @typeInfo(T).@"enum";
            // A handle is a number, and a color has a name.
            if (e.mode == .nonexhaustive) return @fromBackingInt(try take(i, i32, v, name));
            const text = try i.str(v);
            inline for (e.field_names, e.field_values) |word, number| {
                const w = comptime dashes(word);
                if (std.mem.eql(u8, text, w)) return @fromBackingInt(number);
            }
            return i.fail("{s}: \"{s}\" is none of " ++ comptime words(e.field_names), .{ name, text });
        },
    }
}

fn dashes(comptime word: []const u8) []const u8 {
    comptime {
        var out: []const u8 = "";
        for (word) |ch| out = out ++ &[_]u8{if (ch == '_') '-' else ch};
        return out;
    }
}
fn words(comptime all: []const [:0]const u8) []const u8 {
    comptime {
        var out: []const u8 = "";
        for (all) |w| out = out ++ (if (out.len > 0) ", " else "") ++ dashes(w);
        return out;
    }
}

fn give(i: *Interp, r: anytype) Error!Value {
    switch (@TypeOf(r)) {
        void => return .empty,
        f64 => return .{ .double = r },
        i32, u32 => return .{ .int = r },
        bool => return .{ .int = @intFromBool(r) },
        []u8 => return .{ .str = try i.alloc().dupe(u8, r) },
        boat.Words => {
            var out: std.ArrayList(Value) = .empty;
            var words_left = r;
            while (words_left.next()) |w| try out.append(i.alloc(), .{ .str = try i.alloc().dupe(u8, w) });
            return ztcl.value.newList(i.alloc(), out.items);
        },
        []f64 => {
            const out = try i.alloc().alloc(Value, r.len);
            for (out, r) |*o, x| o.* = .{ .double = x };
            return ztcl.value.newList(i.alloc(), out);
        },
        else => |T| {
            const e = @typeInfo(T).@"enum";
            if (e.mode == .nonexhaustive) return .{ .int = @backingInt(r) };
            inline for (e.field_names, e.field_values) |word, number| if (@backingInt(r) == number) return .{ .str = comptime dashes(word) };
            return .empty;
        },
    }
}
