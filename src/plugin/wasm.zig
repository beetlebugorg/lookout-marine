//! Runs a plugin on the WebAssembly engine of ztcl: loads a module, makes an
//! instance under a memory cap, calls the five exports, and moves bytes across
//! the boundary.
//!
//! This file knows nothing about what a plugin does. It is the mechanical
//! layer: the broker supplies the native functions, the host supplies the
//! module bytes and the lifecycle. The engine interprets, on each system: it
//! makes no executable pages, so iOS runs the same code as the others.
//!
//! WASI is compiled in and bounded here — see the WASI section below. It is a
//! floor for language runtimes, not a way out of the sandbox.
//!
//! An `Instance` belongs to whichever thread is currently inside it, one call
//! at a time, with ONE exception: `terminate` is meant to be called from
//! another thread while a call is in flight.
//!
//! Two rules the API depends on:
//!   * Nothing crosses as a host pointer. A plugin sees only app addresses —
//!     offsets into its own linear memory — and the host copies bytes in and
//!     out through them.
//!   * A slice of linear memory is invalidated by any memory growth inside the
//!     module, so it may be used only for the copy it was taken for, never
//!     stored.

const std = @import("std");
const engine = @import("wasm_engine");

/// The memory of modules and instances. Each plugin has its own thread.
const gpa = std.heap.c_allocator;

pub const Error = error{
    OutOfMemory,
    LoadFailed,
    InstantiateFailed,
    MissingExport,
    /// The module trapped. Instance.exception() has the text.
    Trap,
    /// An (app address, length) pair that does not lie inside the module's
    /// linear memory.
    BadAppAddr,
    /// The module's lk_alloc returned null.
    PluginOutOfMemory,
};

/// Why a load or an instantiation failed. A longer message is cut.
pub const ErrBuf = struct {
    bytes: [192]u8 = undefined,
    len: usize = 0,

    pub fn msg(self: *const ErrBuf) []const u8 {
        return self.bytes[0..self.len];
    }
    fn set(self: *ErrBuf, comptime form: []const u8, args: anytype) void {
        var w: std.Io.Writer = .fixed(&self.bytes);
        w.print(form, args) catch {};
        self.len = w.end;
    }
};

// ---- native functions the host offers plugins ----

/// One host import: its name, its types, and the function that takes the
/// arguments out of the slots of the engine.
pub const Native = struct {
    name: []const u8,
    params: []const engine.ValType,
    results: []const engine.ValType,
    call: *const fn (ctx: ?*anyopaque, store: *engine.Store, args: []const u64, results: []u64) engine.Error!void,
};

/// An import `name` that runs `func`. The first parameter of `func` is the
/// calling Instance. A `[*c]` pointer with the u32 after it is a range that the
/// plugin gives, checked against its memory. A range that does not fit traps.
pub fn native(comptime name: []const u8, comptime func: anytype) Native {
    const info = @typeInfo(@TypeOf(func)).@"fn";
    const types = info.param_types;
    const Result = info.return_type.?;
    const H = struct {
        const params: [types.len - 1]engine.ValType = blk: {
            var out: [types.len - 1]engine.ValType = undefined;
            for (&out, types[1..]) |*o, T| o.* = valType(T.?);
            break :blk out;
        };
        const results: []const engine.ValType = if (Result == void) &.{} else &.{valType(Result)};

        fn call(ctx: ?*anyopaque, _: *engine.Store, args: []const u64, out: []u64) engine.Error!void {
            const inst: *Instance = @ptrCast(@alignCast(ctx.?));
            // A native can work for long on one unit, so each one looks first.
            if (inst.halted()) return error.ComputeLimit;
            var a: std.meta.ArgsTuple(@TypeOf(func)) = undefined;
            a[0] = inst;
            inline for (types[1..], 0..) |T, i| {
                a[i + 1] = switch (T.?) {
                    u32 => @truncate(args[i]),
                    i64 => @bitCast(args[i]),
                    [*c]const u8, [*c]u8 => (inst.slice(@truncate(args[i]), @truncate(args[i + 1])) catch return error.OutOfBoundsMemory).ptr,
                    else => unreachable,
                };
            }
            const r = @call(.auto, func, a);
            switch (Result) {
                void => {},
                i32 => out[0] = @as(u32, @bitCast(r)),
                u32 => out[0] = r,
                i64 => out[0] = @bitCast(r),
                else => unreachable,
            }
        }
    };
    return .{ .name = name, .params = &H.params, .results = H.results, .call = H.call };
}

fn valType(comptime T: type) engine.ValType {
    return switch (T) {
        u32, i32, [*c]const u8, [*c]u8 => .i32,
        i64 => .i64,
        else => @compileError("no wasm type for " ++ @typeName(T)),
    };
}

/// What a plugin may import from the module `lookout`. The broker sets it once,
/// before the first instance. A module that imports another name does not
/// instantiate.
pub var natives: []const Native = &.{};

/// Told when a `memory.grow` of `pages` was refused at the cap. The plugin has
/// its -1 already.
pub var on_refused: ?*const fn (user_data: ?*anyopaque, pages: u32, current_bytes: u64) void = null;

// ---- WASI: a language floor, not a capability surface ----
//
// Go and Rust do not produce a module that runs without WASI. Their runtimes
// import wasi_snapshot_preview1 before any of your code executes, and a module
// with an unresolved import does not instantiate. So this section answers it:
// clocks, randomness, and two log streams.
//
//   * NO FILES, NO SOCKETS. Each call that has no answer below gives ENOTSUP,
//     and fd_prestat_get gives EBADF, so a program finds no folder.
//   * NO ENVIRONMENT, NO ARGUMENTS. A plugin can not read the configuration or
//     the command line of the app.
//   * NO SLEEPING. poll_oneoff reports success and no events, and never waits,
//     so a plugin that sleeps spins, and the watchdog ends it. Waiting is what
//     `timer_set` is for. It reports SUCCESS as the runtime of Go ends the
//     program when poll_oneoff fails.
//   * STDOUT AND STDERR ARE LOG LINES, through `stdio_sink`. Stdin is empty.

const wasi_errno = struct {
    const success: u32 = 0;
    const badf: u32 = 8;
    const notsup: u32 = 58;
};

const wasi = [_]Native{
    native("args_get", wasiNothing2),
    native("args_sizes_get", wasiNoWords),
    native("environ_get", wasiNothing2),
    native("environ_sizes_get", wasiNoWords),
    native("clock_time_get", wasiClock),
    native("clock_res_get", wasiClockRes),
    native("random_get", wasiRandom),
    native("sched_yield", wasiYield),
    native("fd_write", wasiFdWrite),
    native("fd_read", wasiFdRead),
    native("fd_close", wasiFdClose),
    native("fd_fdstat_get", wasiFdStat),
    native("fd_prestat_get", wasiNoFolder),
    native("poll_oneoff", wasiPollOneoff),
};

/// Which of a plugin's two output streams a line came from.
pub const Stream = enum { out, err };

/// Where a plugin's WASI stdout and stderr go. `user_data` is what
/// Instance.setUserData put on the calling instance, so a sink can name the
/// plugin the line came from. Until it is set, lines go to the host's stderr.
pub const StdioSink = *const fn (user_data: ?*anyopaque, stream: Stream, line: []const u8) void;
pub var stdio_sink: ?StdioSink = null;

/// Longest line a sink is handed. A longer line is cut, not split.
const max_stdio_line: usize = 512;

fn put(inst: *Instance, comptime T: type, at: u32, v: T) void {
    const to = inst.slice(at, @sizeOf(T)) catch return;
    std.mem.writeInt(T, to[0..@sizeOf(T)], v, .little);
}

fn wasiNothing2(_: *Instance, _: u32, _: u32) u32 {
    return wasi_errno.success;
}
fn wasiNoWords(inst: *Instance, count: u32, size: u32) u32 {
    put(inst, u32, count, 0);
    put(inst, u32, size, 0);
    return wasi_errno.success;
}
fn wasiClock(inst: *Instance, id: u32, _: i64, out: u32) u32 {
    const io = std.Io.Threaded.global_single_threaded.io();
    const t = if (id == 0) std.Io.Clock.real.now(io) else std.Io.Clock.awake.now(io);
    put(inst, u64, out, @intCast(@max(t.nanoseconds, 0)));
    return wasi_errno.success;
}
fn wasiClockRes(inst: *Instance, _: u32, out: u32) u32 {
    put(inst, u64, out, 1);
    return wasi_errno.success;
}
fn wasiRandom(_: *Instance, ptr: [*c]u8, len: u32) u32 {
    std.Io.Threaded.global_single_threaded.io().randomSecure(ptr[0..len]) catch return wasi_errno.notsup;
    return wasi_errno.success;
}
fn wasiYield(_: *Instance) u32 {
    return wasi_errno.success;
}
fn wasiFdRead(inst: *Instance, fd: u32, _: u32, _: u32, nread: u32) u32 {
    if (fd != 0) return wasi_errno.badf;
    put(inst, u32, nread, 0);
    return wasi_errno.success;
}
fn wasiFdClose(_: *Instance, fd: u32) u32 {
    return if (fd <= 2) wasi_errno.success else wasi_errno.badf;
}
fn wasiFdStat(inst: *Instance, fd: u32, out: u32) u32 {
    if (fd > 2) return wasi_errno.badf;
    const to = inst.slice(out, 24) catch return wasi_errno.badf;
    @memset(to, 0);
    to[0] = 2; // a character device
    return wasi_errno.success;
}
fn wasiNoFolder(_: *Instance, _: u32, _: u32) u32 {
    return wasi_errno.badf;
}
fn wasiPollOneoff(inst: *Instance, _: u32, _: u32, _: u32, nevents: u32) u32 {
    put(inst, u32, nevents, 0);
    return wasi_errno.success;
}

/// Writes to 1 and 2 become log lines. A write is logged as it arrives: one
/// `println` is one write in both Go and Rust, so it is one line.
fn wasiFdWrite(inst: *Instance, fd: u32, iovs: u32, count: u32, nwritten: u32) u32 {
    if (fd != 1 and fd != 2) return wasi_errno.badf;
    var written: u32 = 0;
    for (0..count) |i| {
        // The ranges can overlap, so a small list can name much text.
        if (inst.halted()) break;
        const v = inst.slice(iovs +% @as(u32, @truncate(i)) *% 8, 8) catch return wasi_errno.badf;
        const len = std.mem.readInt(u32, v[4..8], .little);
        const bytes = inst.slice(std.mem.readInt(u32, v[0..4], .little), len) catch return wasi_errno.badf;
        writeStdio(inst, if (fd == 2) .err else .out, bytes);
        written +%= len;
    }
    put(inst, u32, nwritten, written);
    return wasi_errno.success;
}

fn writeStdio(inst: *Instance, stream: Stream, bytes: []const u8) void {
    var lines = std.mem.tokenizeAny(u8, bytes, "\r\n");
    while (lines.next()) |whole| {
        if (inst.halted()) return;
        const line = whole[0..@min(whole.len, max_stdio_line)];
        if (stdio_sink) |sink| {
            sink(inst.user_data, stream, line);
        } else {
            std.debug.print("plugin {s}: {s}\n", .{ if (stream == .err) "stderr" else "stdout", line });
        }
    }
}

/// proc_exit traps the instance, so a panic fails the plugin loudly.
fn wasiExit(_: ?*anyopaque, _: *engine.Store, _: []const u64, _: []u64) engine.Error!void {
    return error.Exit;
}
/// Each other call of WASI: nothing that a plugin has.
fn wasiRefused(_: ?*anyopaque, _: *engine.Store, _: []const u64, results: []u64) engine.Error!void {
    for (results) |*r| r.* = wasi_errno.notsup;
}

/// The function that answers an import, or null when the host has none.
fn answer(import: anytype, t: engine.FuncType) ?@FieldType(Native, "call") {
    const is_wasi = std.mem.startsWith(u8, import.module, "wasi_");
    if (is_wasi and std.mem.eql(u8, import.name, "proc_exit")) return wasiExit;
    if (!is_wasi and !std.mem.eql(u8, import.module, "lookout")) return null;
    for (if (is_wasi) &wasi else natives) |n| {
        if (!std.mem.eql(u8, n.name, import.name)) continue;
        if (!sameTypes(n.params, t.params) or !sameTypes(n.results, t.results)) return null;
        return n.call;
    }
    return if (is_wasi) wasiRefused else null;
}
fn sameTypes(a: []const engine.ValType, b: []const engine.ValType) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| if (!std.meta.eql(x, y)) return false;
    return true;
}

// ---- modules and instances ----

pub const Module = struct {
    handle: *engine.Module,
    /// The allocator of `handle`.
    room: *Room,

    /// What a module may need while it is read and after.
    pub const max_bytes = 64 << 20;

    /// Reads and checks a module. The bytes are copied.
    pub fn load(bytes: []const u8, err: *ErrBuf) Error!Module {
        const room = gpa.create(Room) catch return error.LoadFailed;
        errdefer gpa.destroy(room);
        room.* = .{ .max = max_bytes };
        var diag: engine.Diag = .{};
        const handle = engine.decode(room.allocator(), bytes, &diag) catch |e| {
            if (e == error.OutOfMemory) {
                err.set("the module needs more than {d} MB to read", .{max_bytes >> 20});
            } else err.set("{s} at byte {d}", .{ if (diag.msg.len > 0) diag.msg else @errorName(e), diag.offset });
            return error.LoadFailed;
        };
        return .{ .handle = handle, .room = room };
    }

    pub fn deinit(self: *Module) void {
        self.handle.deinit();
        gpa.destroy(self.room);
    }
};

pub const Limits = struct {
    /// Hard cap on linear memory, in 64 KiB wasm pages. Past it `memory.grow`
    /// is refused and the module's own allocation fails; instantiation fails
    /// outright if the module's declared minimum memory exceeds it.
    ///
    /// The HOST sets the real per-plugin budget from
    /// `broker.max_memory_pages`.
    max_memory_pages: u32 = 256,
    /// The most time for the start of a module: its start function and
    /// `_initialize`. No other thread has the instance yet, so no watchdog
    /// can end them.
    start_ms: u32 = 2000,
};

/// An allocator with a limit, for one module while it is read and after, and
/// for one store. The engine takes everything that a module can make from it:
/// memories, tables, objects of the garbage collector, exceptions, and fibers.
const Room = struct {
    used: usize = 0,
    max: usize,

    fn allocator(self: *Room) std.mem.Allocator {
        return .{ .ptr = self, .vtable = &.{ .alloc = alloc, .resize = resize, .remap = remap, .free = free } };
    }
    fn has(self: *const Room, old: usize, new: usize) bool {
        return new <= old or new - old <= self.max -| self.used;
    }
    fn alloc(p: *anyopaque, len: usize, a: std.mem.Alignment, ra: usize) ?[*]u8 {
        const self: *Room = @ptrCast(@alignCast(p));
        if (!self.has(0, len)) return null;
        const out = gpa.rawAlloc(len, a, ra) orelse return null;
        self.used += len;
        return out;
    }
    fn resize(p: *anyopaque, m: []u8, a: std.mem.Alignment, len: usize, ra: usize) bool {
        const self: *Room = @ptrCast(@alignCast(p));
        if (!self.has(m.len, len) or !gpa.rawResize(m, a, len, ra)) return false;
        self.used = self.used - m.len + len;
        return true;
    }
    fn remap(p: *anyopaque, m: []u8, a: std.mem.Alignment, len: usize, ra: usize) ?[*]u8 {
        const self: *Room = @ptrCast(@alignCast(p));
        if (!self.has(m.len, len)) return null;
        const out = gpa.rawRemap(m, a, len, ra) orelse return null;
        self.used = self.used - m.len + len;
        return out;
    }
    fn free(p: *anyopaque, m: []u8, a: std.mem.Alignment, ra: usize) void {
        const self: *Room = @ptrCast(@alignCast(p));
        self.used -= m.len;
        gpa.rawFree(m, a, ra);
    }
};

/// The deepest stack of values, in slots of 8 bytes.
const max_slots = 128 * 1024;
/// The room of the tables of a plugin, in bytes.
const table_bytes = 1024 * 1024;
/// A call looks for `terminate` each time it used this much work: a loop or a
/// call is 1. It is well below a millisecond in most programs.
const units_at_a_time = 100_000;

/// A (app address, length) range inside a plugin's linear memory.
pub const Buf = struct {
    off: u32,
    len: u32,
};

/// It stays at its place in memory, as the engine points at it.
pub const Instance = struct {
    store: engine.Store,
    room: Room,
    /// The end of the time for the start, in nanoseconds of the clock that
    /// does not go back, or null after the start.
    start_end: ?i96,
    inst: *engine.Instance,
    exports: [5]u32,
    max_bytes: u64,
    user_data: ?*anyopaque = null,
    trap: ?[]const u8 = null,
    stopped: std.atomic.Value(bool) = .init(false),

    /// The five exports every plugin provides.
    const names = [5][]const u8{ "lk_abi", "lk_alloc", "lk_free", "lk_start", "lk_event" };

    /// Instantiate under `limits` and resolve the API exports. A module
    /// missing any of the five is not a plugin, so this fails rather than
    /// deferring the error to the first call.
    pub fn create(module: Module, limits: Limits, err: *ErrBuf) Error!*Instance {
        const m = module.handle;
        const max_bytes = @as(u64, limits.max_memory_pages) * engine.page;
        for (m.mems) |mem| if (mem.shared or (mem.min << mem.page_log2) > max_bytes) {
            err.set("a shared memory, or one of {d} pages; the most is {d}", .{ mem.min, limits.max_memory_pages });
            return error.InstantiateFailed;
        };
        const self = try gpa.create(Instance);
        errdefer gpa.destroy(self);
        self.* = .{
            .store = undefined,
            // A memory that grows can be there two times for a moment.
            .room = .{ .max = @intCast(2 * max_bytes + 4 * table_bytes) },
            .start_end = now() + @as(i96, limits.start_ms) * std.time.ns_per_ms,
            .inst = undefined,
            .exports = undefined,
            .max_bytes = max_bytes,
        };
        self.store = .init(self.room.allocator());
        self.store.fixUnits();
        errdefer self.store.deinit();
        // The whole stack at once, so `fits` sees memories and tables only.
        self.store.max_slots = max_slots;
        self.store.ensureStack(max_slots) catch return error.OutOfMemory;
        self.store.units.* = 0;
        self.store.more_units = .{ .ctx = self, .give = giveUnits };
        self.store.grow_hook = .{ .ctx = self, .fits = fits };

        const imports = try gpa.alloc(engine.Extern, m.imports.len);
        defer gpa.free(imports);
        for (imports, m.imports) |*to, import| {
            const t = switch (import.desc) {
                .func => |i| m.types[i],
                else => {
                    err.set("no import {s}.{s}: a plugin imports functions only", .{ import.module, import.name });
                    return error.InstantiateFailed;
                },
            };
            const func = answer(import, t) orelse {
                err.set("unknown import {s}.{s}", .{ import.module, import.name });
                return error.InstantiateFailed;
            };
            to.* = .{ .func = try self.store.addHost(t, .{ .ctx = self, .call = func }) };
        }
        self.inst = self.store.instantiate(m, imports) catch |e| {
            err.set("{s}", .{if (e == error.LinkFailed) self.store.link_msg else engine.trapText(e)});
            return error.InstantiateFailed;
        };
        for (&self.exports, names) |*to, name| to.* = self.lookup(name) orelse {
            err.set("no export {s}", .{name});
            return error.MissingExport;
        };
        // The runtime of a language starts in this one, before any other
        // export. A module with no runtime has none.
        if (self.lookup("_initialize")) |f| self.call(f, &.{}, &.{}) catch {
            err.set("_initialize: {s}", .{self.trap orelse ""});
            return error.InstantiateFailed;
        };
        self.start_end = null;
        return self;
    }

    pub fn destroy(self: *Instance) void {
        self.store.deinit();
        gpa.destroy(self);
    }

    fn giveUnits(ctx: ?*anyopaque) u64 {
        const self: *Instance = @ptrCast(@alignCast(ctx.?));
        return if (self.halted()) 0 else units_at_a_time;
    }

    /// True when the call in flight has to end.
    fn halted(self: *Instance) bool {
        if (self.stopped.load(.acquire)) return true;
        return if (self.start_end) |end| now() > end else false;
    }

    fn now() i96 {
        return std.Io.Clock.awake.now(std.Io.Threaded.global_single_threaded.io()).nanoseconds;
    }

    /// The cap of the memory. The tables have a room of their own, so a module
    /// can use its memory up to the last page.
    fn fits(ctx: ?*anyopaque, more: usize) bool {
        const self: *Instance = @ptrCast(@alignCast(ctx.?));
        var memory: u64 = 0;
        var tables: u64 = 0;
        for (self.store.instances.items) |x| {
            for (x.own_mems[0..x.made_mems]) |m| memory += m.bytes.len;
            for (x.own_tables[0..x.made_tables]) |t| tables += t.refs.items.len * 8;
        }
        const whole_pages = more % engine.page == 0;
        if (self.room.has(0, more) and memory + tables + more <= self.max_bytes + table_bytes and
            (!whole_pages or memory + more <= self.max_bytes)) return true;
        if (on_refused) |f| f(self.user_data, @intCast(more / engine.page), memory);
        return false;
    }

    /// Pointer handed to every native this instance calls: the broker's
    /// per-plugin state.
    pub fn setUserData(self: *Instance, ptr: ?*anyopaque) void {
        self.user_data = ptr;
    }

    /// The text of the last trap, or null. Cleared by clearException().
    pub fn exception(self: *Instance) ?[]const u8 {
        return self.trap;
    }

    pub fn clearException(self: *Instance) void {
        self.trap = null;
    }

    /// Stop whatever this instance is doing, FROM ANOTHER THREAD. The call in
    /// flight fails as if it had trapped, so the thread inside the module
    /// returns error.Trap and unwinds normally; a plugin spinning in a loop
    /// that calls nothing stops too. This is the host watchdog's only weapon.
    /// Each later call fails as well.
    pub fn terminate(self: *Instance) void {
        self.stopped.store(true, .release);
    }

    /// An exported function by name. The tests use it for more than the five.
    pub fn lookup(self: *Instance, name: []const u8) ?u32 {
        return switch (self.inst.exportOf(name) orelse return null) {
            .func => |f| f,
            else => null,
        };
    }

    /// Call into the module, with one slot for each argument and each result.
    pub fn call(self: *Instance, func: u32, args: []const u64, results: []u64) Error!void {
        const t = self.store.funcs.items[func].type;
        if (t.params.len != args.len or t.results.len != results.len) {
            self.trap = "the function has other arguments";
            return error.Trap;
        }
        if (self.stopped.load(.acquire)) {
            self.trap = "stopped by the host";
            return error.Trap;
        }
        self.store.invoke(func, args, results) catch |e| {
            self.trap = if (self.stopped.load(.acquire)) "stopped by the host" else engine.trapText(e);
            return error.Trap;
        };
    }

    // ---- the five exports ----

    /// lk_abi() — the API version the module speaks. 1 is the only one this
    /// host accepts; the caller decides what to do with anything else.
    pub fn apiVersion(self: *Instance) Error!u32 {
        var r: [1]u64 = undefined;
        try self.call(self.exports[0], &.{}, &r);
        return @truncate(r[0]);
    }

    /// lk_alloc(len) — space inside the module for an inbound payload.
    /// Returns the app address; a module that cannot allocate returns null,
    /// which surfaces as PluginOutOfMemory.
    pub fn alloc(self: *Instance, len: u32) Error!Buf {
        var r: [1]u64 = undefined;
        try self.call(self.exports[1], &.{len}, &r);
        const off: u32 = @truncate(r[0]);
        if (off == 0) return error.PluginOutOfMemory;
        return .{ .off = off, .len = len };
    }

    /// lk_free(ptr, len) — hand a buffer back.
    pub fn free(self: *Instance, buf: Buf) Error!void {
        try self.call(self.exports[2], &.{ buf.off, buf.len }, &.{});
    }

    /// lk_start(ptr, len) — the start JSON. Non-zero means the plugin refused
    /// to start.
    pub fn start(self: *Instance, json: []const u8) Error!i32 {
        const buf = try self.writeAlloc(json);
        defer self.free(buf) catch {};
        var r: [1]u64 = undefined;
        try self.call(self.exports[3], &.{ buf.off, buf.len }, &r);
        return @bitCast(@as(u32, @truncate(r[0])));
    }

    /// lk_event(kind, handle, ptr, len) with a payload already in plugin
    /// memory. The caller owns `payload` and frees it after the call, so one
    /// buffer can serve a burst of events.
    pub fn event(self: *Instance, kind: u32, handle: u64, payload: Buf) Error!i32 {
        var r: [1]u64 = undefined;
        try self.call(self.exports[4], &.{ kind, handle, payload.off, payload.len }, &r);
        return @bitCast(@as(u32, @truncate(r[0])));
    }

    /// lk_event with a host buffer: allocate inside the module, copy, call,
    /// free. The common path for a store update or a chunk of TCP data.
    pub fn eventWith(self: *Instance, kind: u32, handle: u64, payload: []const u8) Error!i32 {
        const buf = try self.writeAlloc(payload);
        defer self.free(buf) catch {};
        return self.event(kind, handle, buf);
    }

    // ---- linear memory ----

    /// A host slice over an (app address, length) range, rejecting anything
    /// outside linear memory. Valid only until the module's memory grows.
    pub fn slice(self: *Instance, off: u32, len: u32) Error![]u8 {
        // A zero-length range has no address to check and nothing to read.
        if (len == 0) return @constCast(&[_]u8{});
        const m = self.inst.memory() orelse return error.BadAppAddr;
        return (m.at(off, 0, len) catch return error.BadAppAddr)[0..len];
    }

    /// Allocate through the module's lk_alloc and copy `bytes` in. The
    /// returned Buf belongs to the caller, who passes it to lk_event/lk_start
    /// and then frees it.
    pub fn writeAlloc(self: *Instance, bytes: []const u8) Error!Buf {
        const buf = try self.alloc(@intCast(bytes.len));
        errdefer self.free(buf) catch {};
        const dst = try self.slice(buf.off, buf.len);
        @memcpy(dst, bytes);
        return buf;
    }
};
