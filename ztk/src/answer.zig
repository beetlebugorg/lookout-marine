//! The way back from the other threads to the main thread: the answers of
//! questions, and the events.
//!
//! **A question** is a command with `-command CMD`. `ask` makes its node on the
//! main thread, the node goes with the job, and the thread that did the job
//! gives it back with `ok` or `fail`. `drain` then calls `CMD ok VALUE` or
//! `CMD error MESSAGE` on the main thread. The node exists before the job
//! starts, so an answer needs no new memory to arrive: it comes exactly once,
//! also when the memory ends or the chart closes.
//!
//! **An event** says "this changed, read it again" and has no data. Events with
//! the same name that wait become one.
//!
//! `CMD` is a list, and the answer goes to it as one more word each. So a
//! vessel with the name `[exit]` is text and never a script.

const std = @import("std");
const ztcl = @import("ztcl");
const Allocator = std.mem.Allocator;
const Value = ztcl.Value;

/// The events on `.`, with the names of ztk/README.md.
pub const Event = enum {
    LookoutView,
    LookoutFollow,
    LookoutChart,
    LookoutBoat,
    LookoutAlerts,
    LookoutMariner,
    LookoutLibrary,
    LookoutRaster,
    LookoutOnline,
    LookoutNoaa,
    LookoutPlugins,
    LookoutTable,
    LookoutGuests,
    LookoutShips,

    pub const Set = packed struct(u32) {
        LookoutView: bool = false,
        LookoutFollow: bool = false,
        LookoutChart: bool = false,
        LookoutBoat: bool = false,
        LookoutAlerts: bool = false,
        LookoutMariner: bool = false,
        LookoutLibrary: bool = false,
        LookoutRaster: bool = false,
        LookoutOnline: bool = false,
        LookoutNoaa: bool = false,
        LookoutPlugins: bool = false,
        LookoutTable: bool = false,
        LookoutGuests: bool = false,
        LookoutShips: bool = false,
        unused: u18 = 0,
    };
};

/// A value that a thread with no interpreter can make. Its memory is the
/// arena of the question.
pub const Data = union(enum) {
    none,
    int: i64,
    number: f64,
    text: []const u8,
    bytes: []const u8,
    list: []const Data,
    dict: []const Field,

    pub const Field = struct { []const u8, Data };

    pub fn value(d: Data, it: *ztcl.Interp) ztcl.Error!Value {
        const a = it.alloc();
        return switch (d) {
            .none => .empty,
            .int => |i| .{ .int = i },
            .number => |x| .{ .double = x },
            .text => |t| .{ .str = try a.dupe(u8, t) },
            .bytes => |b| try ztcl.value.newBytes(a, try a.dupe(u8, b)),
            .list => |items| blk: {
                const out = try a.alloc(Value, items.len);
                @memset(out, .empty);
                for (items, out) |x, *o| o.* = try x.value(it);
                break :blk try ztcl.value.newList(a, out);
            },
            .dict => |fields| blk: {
                const out = try a.alloc(Value, fields.len * 2);
                @memset(out, .empty);
                for (fields, 0..) |f, i| {
                    out[2 * i] = .{ .str = try a.dupe(u8, f[0]) };
                    out[2 * i + 1] = try f[1].value(it);
                }
                break :blk try ztcl.value.newList(a, out);
            },
        };
    }
};

pub const Question = struct {
    next: ?*Question = null,
    /// The command prefix, owned.
    command: []const u8,
    arena: std.heap.ArenaAllocator,
    good: bool = false,
    data: Data = .none,
};

pub const Answers = struct {
    /// Used from more than one thread.
    gpa: Allocator,
    io: std.Io,
    /// Ends the wait of the main thread, which then calls `drain`. Called from
    /// any thread.
    wake: *const fn (ctx: ?*anyopaque) void,
    /// Sends an event to `.`, on the main thread.
    send: *const fn (ctx: ?*anyopaque, name: [:0]const u8) void,
    /// Runs the script of an answer, on the main thread: at the global level,
    /// because a `vwait` in a procedure can be waiting, and with its error to
    /// the background handler, because no caller waits for it.
    run: *const fn (ctx: ?*anyopaque, script: []const u8) void,
    ctx: ?*anyopaque = null,

    lock: std.Io.Mutex = .init,
    // Under `lock`:
    first: ?*Question = null,
    last: ?*Question = null,
    events: Event.Set = .{},

    /// The node of a new question. It must come back with `ok` or `fail`.
    pub fn ask(a: *Answers, command: []const u8) Allocator.Error!*Question {
        const q = try a.gpa.create(Question);
        errdefer a.gpa.destroy(q);
        q.* = .{ .command = try a.gpa.dupe(u8, command), .arena = .init(a.gpa) };
        return q;
    }

    /// The answer `data`, made in `q.arena`. From any thread.
    pub fn ok(a: *Answers, q: *Question, data: Data) void {
        q.good = true;
        q.data = data;
        a.push(q);
    }

    /// The answer that it did not work, and why, in one sentence. From any
    /// thread.
    pub fn fail(a: *Answers, q: *Question, message: []const u8) void {
        q.good = false;
        q.data = .{ .text = q.arena.allocator().dupe(u8, message) catch "out of memory" };
        a.push(q);
    }

    fn push(a: *Answers, q: *Question) void {
        {
            a.lock.lockUncancelable(a.io);
            defer a.lock.unlock(a.io);
            q.next = null;
            if (a.last) |l| l.next = q else a.first = q;
            a.last = q;
        }
        a.wake(a.ctx);
    }

    /// Something changed. From any thread.
    pub fn changed(a: *Answers, set: Event.Set) void {
        const new: u32 = @bitCast(set);
        if (new == 0) return;
        {
            a.lock.lockUncancelable(a.io);
            defer a.lock.unlock(a.io);
            const old: u32 = @bitCast(a.events);
            a.events = @bitCast(old | new);
            // The main thread knows already.
            if (old | new == old) return;
        }
        a.wake(a.ctx);
    }

    /// Calls the commands of the answers that came, then sends the events.
    /// Only the main thread. Gives true when a script ran.
    pub fn drain(a: *Answers, it: *ztcl.Interp) bool {
        a.lock.lockUncancelable(a.io);
        var q = a.first;
        const events: u32 = @bitCast(a.events);
        a.first = null;
        a.last = null;
        a.events = .{};
        a.lock.unlock(a.io);
        const ran = q != null or events != 0;
        while (q) |x| {
            q = x.next;
            defer a.free(x);
            // Only the end of the memory of the interpreter can fail here.
            a.run(a.ctx, script(it, x) catch continue);
        }
        inline for (comptime std.enums.values(Event)) |e| {
            if (events & (@as(u32, 1) << @backingInt(e)) != 0) a.send(a.ctx, @tagName(e));
        }
        return ran;
    }

    /// `CMD ok VALUE` with each word quoted.
    fn script(it: *ztcl.Interp, q: *Question) ztcl.Error![]const u8 {
        const a = it.alloc();
        const prefix = try it.list(.{ .str = try a.dupe(u8, q.command) });
        const words = try a.alloc(Value, prefix.len + 2);
        @memcpy(words[0..prefix.len], prefix);
        words[prefix.len] = .{ .str = if (q.good) "ok" else "error" };
        words[prefix.len + 1] = try q.data.value(it);
        return it.str(try ztcl.value.newList(a, words));
    }

    fn free(a: *Answers, q: *Question) void {
        q.arena.deinit();
        a.gpa.free(q.command);
        a.gpa.destroy(q);
    }

    /// Frees the answers that nobody took. After the end of the other threads.
    pub fn deinit(a: *Answers) void {
        while (a.first) |q| {
            a.first = q.next;
            a.free(q);
        }
        a.last = null;
    }
};
