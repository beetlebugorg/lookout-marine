//! What each area of `lookout::` shares: the table of its verbs, the reading of
//! the arguments, and the errors.
//!
//! An area is one file in `areas/`:
//!
//!     pub const run = command.area("chart", .{ .zoom = zoom, .scale = scale });
//!
//!     fn zoom(c: Call) ztcl.Error!Value {
//!         try c.count(1, null, "steps ?-at {x y}?");
//!         const o = try c.options(1, struct { at: ?[2]f64 = null });
//!         ...
//!     }
//!
//! `main.zig` gives it to the interpreter as `lookout::chart`.
//!
//! An error has the code `LOOKOUT AREA REASON`, such as `LOOKOUT chart NUMBER`.
//! The reasons: `ARGS` the wrong count, `VERB` no such verb, `OPTION` no such
//! option, or two that do not go together, `NUMBER`, `BOOL`, `POINT`, `PLACE`
//! a wrong value, `FULL` no more room.

const std = @import("std");
const ztcl = @import("ztcl");
const answer = @import("answer.zig");
const Chart = @import("chart.zig").Chart;
const Value = ztcl.Value;

/// The parts of the app that the commands use. One program has one.
pub const App = struct {
    chart: *Chart,
    answers: *answer.Answers,
};

/// A command of ztcl has no place for a pointer of its own. Set before the
/// first command runs.
pub var app: App = undefined;

/// The command `lookout::NAME`. `verbs` has one function for each verb.
pub fn area(comptime name: []const u8, comptime verbs: anytype) ztcl.interp.NativeFn {
    const names = @typeInfo(@TypeOf(verbs)).@"struct".field_names;
    return struct {
        fn run(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
            var c: Call = .{ .it = it, .area = name, .verb = "verb", .args = &.{} };
            if (argv.len < 2) return c.usage("?argument ...?");
            const verb = try it.str(argv[1]);
            c.args = argv[2..];
            inline for (names) |n| {
                if (std.mem.eql(u8, verb, n)) {
                    c.verb = n;
                    return @field(verbs, n)(c);
                }
            }
            return c.fail("VERB", "unknown verb \"{s}\": must be " ++ comptime oneOf(names), .{verb});
        }
    }.run;
}

fn oneOf(comptime names: []const []const u8) []const u8 {
    var out: []const u8 = names[0];
    for (names[1..], 1..) |n, i| {
        out = out ++ (if (names.len == 2) " or " else if (i == names.len - 1) ", or " else ", ") ++ n;
    }
    return out;
}

/// One call of a verb. `args` has the words after the verb.
pub const Call = struct {
    it: *ztcl.Interp,
    area: []const u8,
    verb: []const u8,
    args: []const Value,

    pub fn fail(c: Call, comptime reason: []const u8, comptime fmt: []const u8, args: anytype) ztcl.Error {
        const code = try std.fmt.allocPrint(c.it.alloc(), "LOOKOUT {s} " ++ reason, .{c.area});
        return c.it.failCode(code, fmt, args);
    }

    fn usage(c: Call, words: []const u8) ztcl.Error {
        return c.fail("ARGS", "wrong # args: should be \"lookout::{s} {s}{s}{s}\"", .{ c.area, c.verb, if (words.len > 0) " " else "", words });
    }

    /// An error if the count of the words is not in the range. `words` is what
    /// the message says of them.
    pub fn count(c: Call, min: usize, max: ?usize, words: []const u8) ztcl.Error!void {
        if (c.args.len < min or (max != null and c.args.len > max.?)) return c.usage(words);
    }

    pub fn text(c: Call, i: usize) ztcl.Error![]const u8 {
        return c.it.str(c.args[i]);
    }

    pub fn number(c: Call, i: usize) ztcl.Error!f64 {
        return c.toNumber(c.args[i]);
    }

    pub fn whole(c: Call, i: usize) ztcl.Error!i64 {
        if (ztcl.expr.numberOf(c.it, c.args[i]) catch null) |x| if (x == .int) return x.int;
        return c.fail("NUMBER", "expected an integer but got \"{s}\"", .{try c.text(i)});
    }

    pub fn boolean(c: Call, i: usize) ztcl.Error!bool {
        return c.toBool(c.args[i]);
    }

    /// The place of the words `i` and `i + 1`: `LON LAT`.
    pub fn place(c: Call, i: usize) ztcl.Error![2]f64 {
        const lon = try c.number(i);
        const lat = try c.number(i + 1);
        // A swap of the two is a common mistake, and often shows here.
        if (@abs(lon) > 180 or @abs(lat) > 90)
            return c.fail("PLACE", "expected a longitude and a latitude but got \"{s} {s}\"", .{ try c.text(i), try c.text(i + 1) });
        return .{ lon, lat };
    }

    /// The options from word `first`. Each field of `T` is one option: `at` is
    /// `-at`. A field has its default. The types: `f64`, `bool`, `[]const u8`,
    /// `[2]f64` for a point, and an optional of these.
    pub fn options(c: Call, first: usize, comptime T: type) ztcl.Error!T {
        const names = @typeInfo(T).@"struct".field_names;
        var out: T = .{};
        var i = first;
        next: while (i < c.args.len) : (i += 2) {
            const word = try c.text(i);
            inline for (names) |n| {
                if (std.mem.eql(u8, word, "-" ++ n)) {
                    if (i + 1 == c.args.len) return c.fail("ARGS", "value for \"{s}\" missing", .{word});
                    @field(out, n) = try c.to(@FieldType(T, n), c.args[i + 1]);
                    continue :next;
                }
            }
            return c.fail("OPTION", "unknown option \"{s}\": must be " ++ comptime oneOf(dashed(names)), .{word});
        }
        return out;
    }

    fn dashed(comptime names: []const []const u8) []const []const u8 {
        var out: [names.len][]const u8 = undefined;
        for (names, &out) |n, *o| o.* = "-" ++ n;
        const done = out;
        return &done;
    }

    fn to(c: Call, comptime T: type, v: Value) ztcl.Error!T {
        return switch (T) {
            f64 => c.toNumber(v),
            bool => c.toBool(v),
            []const u8 => c.it.str(v),
            [2]f64 => {
                const l = c.it.list(v) catch &.{};
                if (l.len != 2) return c.fail("POINT", "expected a point \"x y\" but got \"{s}\"", .{try c.it.str(v)});
                return .{ try c.toNumber(l[0]), try c.toNumber(l[1]) };
            },
            else => try c.to(@typeInfo(T).optional.child, v),
        };
    }

    pub fn toNumber(c: Call, v: Value) ztcl.Error!f64 {
        const x = (ztcl.expr.numberOf(c.it, v) catch null) orelse
            return c.fail("NUMBER", "expected a number but got \"{s}\"", .{try c.it.str(v)});
        const f: f64 = switch (x) {
            .double => |d| d,
            .int => |n| @floatFromInt(n),
            // An integer with more than 64 bits.
            else => std.fmt.parseFloat(f64, try c.it.str(x)) catch std.math.inf(f64),
        };
        // A number that is not one must not go into the camera.
        if (!std.math.isFinite(f)) return c.fail("NUMBER", "expected a number but got \"{s}\"", .{try c.it.str(v)});
        return f;
    }

    fn toBool(c: Call, v: Value) ztcl.Error!bool {
        return ztcl.expr.truthy(c.it, v) catch
            c.fail("BOOL", "expected a boolean but got \"{s}\"", .{try c.it.str(v)});
    }

    /// A list from Zig values: floats, integers, texts, and values.
    pub fn list(c: Call, items: anytype) ztcl.Error!Value {
        var out: [items.len]Value = @splat(.empty);
        inline for (items, 0..) |x, i| out[i] = switch (@TypeOf(x)) {
            f64 => .{ .double = x },
            f32 => .{ .double = @floatCast(x) },
            Value => x,
            else => .{ .str = x },
        };
        return ztcl.value.newList(c.it.alloc(), &out);
    }
};
