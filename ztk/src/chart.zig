//! The chart thread: it owns the `lookout *`, does the jobs, asks the core when
//! a frame is due, draws it, and copies the state for the main thread.
//!
//! **Why a thread.** Each call with a `lookout *` takes one lock, and a frame
//! holds that lock until it is on the screen. The main thread never makes such
//! a call, so a button never waits for a frame, and no call can meet a handle
//! that closes.
//!
//! **A job** is a function and a copy of its arguments:
//!
//!     try ch.act(goJob, .{ .lon = lon, .lat = lat });         an action
//!     try ch.keep(apply, new);                                a choice to keep
//!     try ch.ask(command, placeJob, .{ .x = x, .y = y });     a question
//!     try ch.askAside(command, seen, .{ .x = x, .y = y }, waterJob);
//!                                                             one that takes long
//!
//! **A question that takes long** has a thread of its own, so no frame waits
//! for it. The chart thread only notes what the question needs from the view,
//! in the order of the jobs. So its answer is the one of that moment, and it can
//! come after the answer of a later question.
//!
//! The jobs run in order. Drags that wait are added up, so a slow frame never
//! makes a queue of old moves. `copy` copies each text and each list in the
//! arguments, so a job never reads memory of the interpreter. A job that waits
//! when the app closes is dropped, but not a choice: that one goes to the
//! settings file first.
//!
//! **The frames.** `lookout_frame_next` says render, wait, or idle. With `idle`
//! and no job the thread sleeps with no timer. The core ends that sleep when a
//! plugin has something new (`lookout_set_wake`).

const std = @import("std");
const c = @import("c.zig");
const answer = @import("answer.zig");
const mariner = @import("areas/mariner.zig");
const state = @import("state.zig");
const Guests = @import("guests.zig").Guests;
const Library = @import("library.zig").Library;
const Noaa = @import("areas/noaa.zig").Noaa;
const Online = @import("areas/online.zig").Online;
const Pictures = @import("pictures.zig").Pictures;
const way = @import("way.zig");
const Allocator = std.mem.Allocator;
const State = state.State;

pub const Data = answer.Data;
/// `Fail` has its message in `Chart.message` (`Chart.fail`).
pub const Failure = error{ Fail, OutOfMemory };

/// The size of the chart widget: points, and pixels for each point.
pub const Size = struct { w: u32 = 1024, h: u32 = 768, density: f32 = 1 };

/// The way of the chart to the screen (`surface.zig`). Each function runs on
/// the chart thread.
pub const Surface = struct {
    ctx: ?*anyopaque = null,
    /// Opens the charts `paths` on this surface. With none, the core shows the
    /// coastline of the world. Null when it does not work.
    open: *const fn (ctx: ?*anyopaque, paths: []const [*:0]const u8, size: Size) ?*c.Handle,
    /// Draws one frame. `size` is the one that the core has.
    draw: *const fn (ctx: ?*anyopaque, h: *c.Handle, size: Size) Drawn,
    /// The chart `h` ends after this call.
    close: ?*const fn (ctx: ?*anyopaque, h: *c.Handle) void = null,
    /// The next frame shows another view, far from that of the last one: how
    /// to come there. Without it the chart jumps.
    leap: ?*const fn (ctx: ?*anyopaque, w: way.Way) void = null,
    /// On the main thread: ends the motion of a long way, and says what shows
    /// of it now.
    arrive: ?*const fn () void = null,
    motion: ?*const fn () ?way.Motion = null,
    /// On the main thread: the number of the long way whose view is on the screen,
    /// or null until that of the last one is there.
    trip: ?*const fn () ?u32 = null,
    /// The least time between two frames. 0 for a surface whose `draw` waits
    /// for the screen.
    frame_ms: i64 = 8,

    pub const Drawn = enum {
        drawn,
        /// No picture this time, for example while a chart opens.
        later,
        /// The screen still has each picture that this surface can have.
        busy,
        /// No picture now. The next frame comes after the next job, for example
        /// the one that gives the surface back.
        hidden,
    };
};

/// The view before a move, and the motion from there after it: the glide of the
/// core on a short way, and that of the widget on a long one (`way.zig`).
pub const Before = struct {
    x: *Chart,
    h: *c.Handle,
    v: c.View = .{},

    pub fn at(x: *Chart, h: *c.Handle) Before {
        var b: Before = .{ .x = x, .h = h };
        x.api.get_view(h, &b.v);
        return b;
    }

    pub fn glideOn(b: Before) void {
        const x = b.x;
        const seconds = x.glide orelse return;
        if (x.surface.leap) |leap| {
            const size: [2]f64 = .{ @floatFromInt(x.size.w), @floatFromInt(x.size.h) };
            const m = b.map(size);
            if (way.long(m, size)) return leap(x.surface.ctx, .{ .map = m, .seconds = seconds });
        }
        if (seconds > 0) x.api.glide_from(b.h, &b.v, seconds);
    }

    /// Where a point of the old view lies in the one that is set now
    fn map(b: Before, size: [2]f64) way.Map {
        const api = b.x.api;
        var v: c.View = .{};
        api.get_view(b.h, &v);
        // The middle of the old view, on the screen of the new one
        var px: f32 = 0;
        var py: f32 = 0;
        api.geo_to_screen(b.h, b.v.lon, b.v.lat, &px, &py);
        return .through(@exp2(v.zoom - b.v.zoom), std.math.degreesToRadians(v.rotation_deg - b.v.rotation_deg), .{ size[0] / 2, size[1] / 2 }, .{ px, py });
    }
};

const Job = struct {
    next: ?*Job = null,
    arena: std.heap.ArenaAllocator,
    question: ?*answer.Question = null,
    /// Done also when the app closes.
    keep: bool = false,
    work: union(enum) {
        pan: [2]f64,
        call: struct {
            args: *const anyopaque,
            run: Run,
            /// For the thread of the questions: gives the arguments of `run`.
            see: ?*const fn (ch: *Chart, a: Allocator, args: *const anyopaque) Failure!*const anyopaque = null,
        },
    },

    const Run = *const fn (ch: *Chart, a: Allocator, args: *const anyopaque) Failure!Data;
};

pub const Chart = struct {
    /// Used from two threads.
    gpa: Allocator,
    io: std.Io,
    api: *const c.Api,
    surface: Surface,
    answers: *answer.Answers,
    shared: state.Shared,
    alerts: state.List,
    /// The plugins that this app runs
    guests: Guests,
    library: Library,
    noaa: Noaa,
    online: Online,
    /// The folder of the plugins that come with the app, or null.
    plugins: ?[:0]const u8 = null,
    /// The settings file, or null. It ends after `stop`.
    store: ?*c.Store = null,
    /// The settings had a place of the chart when the app started.
    remembers: bool = false,
    /// The count of the `open` that the script gave. Only the main thread.
    asked: u32 = 0,
    /// How many orders to go to another place the chart thread has not done
    leaving: std.atomic.Value(u32) = .init(0),
    thread: ?std.Thread = null,

    lock: std.Io.Mutex = .init,
    due: std.Io.Condition = .init,
    // Under `lock`:
    first: ?*Job = null,
    last: ?*Job = null,
    quit: bool = false,
    /// A plugin has something new, and the core had stopped the frames.
    woken: bool = false,
    /// The questions that take long, for their thread.
    asides: Asides = .{},

    // Only the chart thread:
    /// The chart, or null. A job that needs it calls `handle`.
    h: ?*c.Handle = null,
    /// The seconds of a glide to a new view. Null before a screen said it: then
    /// only a zoom eases.
    glide: ?f64 = null,
    size: Size = .{},
    now: State = .{},
    places: [state.max_pins]Place = undefined,
    /// The paths of `now.values`. An empty one is not in use.
    paths: [state.max_values]Path = @splat(@splat(0)),
    /// The `lookout_alerts_seq` of `alerts`. Null reads them again.
    alerts_seq: ?u64 = null,
    /// The settings that the person chose, for each chart that opens.
    mariner: c.Mariner = .{},
    /// The draft and the water below the keel in meters, or 0 while the person has
    /// chosen none
    boat: [2]f64 = .{ 0, 0 },
    /// How much of the foot of the chart the app covers, in points
    foot: f32 = 0,
    /// The scheme that the picture must get, and since when
    scheme: c_int = 0,
    scheme_at: i64 = 0,
    /// A font for names in other scripts. The core borrows it.
    font: ?[]const u8 = null,
    /// The app closes: a job only writes down its choice, and starts nothing.
    closes: bool = false,
    /// The reason of `error.Fail`.
    message: []const u8 = "",

    /// The files of the chart `h`, as they were when it opened
    files: std.StringHashMapUnmanaged(?Stamp) = .empty,
    /// Charts came to `h`, and the core still looks which languages they have.
    asks_languages: bool = false,

    /// The pictures of charts that the chart `h` has
    pictures: Pictures = .{},

    /// A file that was made again has another one.
    const Stamp = struct { size: u64, mtime: i96 };

    const Asides = struct {
        thread: ?std.Thread = null,
        due: std.Io.Condition = .init,
        /// The last one has its answer.
        done: std.Io.Condition = .init,
        first: ?*Job = null,
        last: ?*Job = null,
        works: bool = false,
        quit: bool = false,
    };

    /// The place of a pin on the earth.
    pub const Place = struct { id: u32, lon: f64, lat: f64 };
    /// A path of `boat value`, with a 0 at its end.
    pub const Path = [96]u8;

    /// `ch` must stay at its address until `stop`.
    pub fn start(ch: *Chart) !void {
        ch.mariner = mariner.start(ch, true);
        ch.thread = try std.Thread.spawn(.{}, run, .{ch});
    }

    /// Ends the thread and closes the chart. Each question that waits gets the
    /// answer that the chart is closed. Only the main thread.
    pub fn stop(ch: *Chart) void {
        {
            ch.lock.lockUncancelable(ch.io);
            defer ch.lock.unlock(ch.io);
            ch.quit = true;
        }
        ch.due.signal(ch.io);
        if (ch.thread) |t| t.join();
        ch.thread = null;
        // A job that came after the end, or before a start.
        ch.dropJobs(ch.take(.none).jobs);
        ch.alerts.deinit();
        ch.guests.deinit();
        ch.library.deinit();
        ch.noaa.state.deinit();
        ch.online.state.deinit();
        ch.pictures.deinit(ch.gpa);
        ch.forgetFiles();
        ch.files.clearAndFree(ch.gpa);
    }

    // ---- For the main thread ------------------------------------------------

    /// The state after the last frame.
    pub fn read(ch: *Chart) State {
        return ch.shared.get();
    }

    /// Does `f(ch, args)` on the chart thread.
    pub fn act(ch: *Chart, comptime f: anytype, args: anytype) Allocator.Error!void {
        try ch.order(f, args, false);
    }

    /// As `act`, for an order that can take the chart far away. Until the thread did it,
    /// the screen shows a place that the chart leaves (`leaving`).
    pub fn leave(ch: *Chart, comptime f: anytype, args: anytype) Allocator.Error!void {
        const S = struct {
            fn call(x: *Chart, a: @TypeOf(args)) void {
                defer _ = x.leaving.fetchSub(1, .release);
                f(x, a);
            }
        };
        _ = ch.leaving.fetchAdd(1, .monotonic);
        errdefer _ = ch.leaving.fetchSub(1, .monotonic);
        try ch.act(S.call, args);
    }

    /// As `act`, for a choice of the person that a next start must know. The
    /// chart thread can be busy for a second, and the app can close in it.
    pub fn keep(ch: *Chart, comptime f: anytype, args: anytype) Allocator.Error!void {
        try ch.order(f, args, true);
    }

    fn order(ch: *Chart, comptime f: anytype, args: anytype, kept: bool) Allocator.Error!void {
        const Args = @TypeOf(args);
        const S = struct {
            fn call(x: *Chart, _: Allocator, p: *const anyopaque) Failure!Data {
                f(x, @as(*const Args, @ptrCast(@alignCast(p))).*);
                return .none;
            }
        };
        const j = try ch.job(args, S.call);
        j.keep = kept;
        ch.push(j);
    }

    /// Does `f(ch, arena, args)` on the chart thread, and gives its result to
    /// `command`. The result lies in `arena`, or is static.
    pub fn ask(ch: *Chart, command: []const u8, comptime f: anytype, args: anytype) Allocator.Error!void {
        try ch.question(command, f, args, false);
    }

    /// As `ask`, for a choice as in `keep`.
    pub fn askAndKeep(ch: *Chart, command: []const u8, comptime f: anytype, args: anytype) Allocator.Error!void {
        try ch.question(command, f, args, true);
    }

    fn question(ch: *Chart, command: []const u8, comptime f: anytype, args: anytype, kept: bool) Allocator.Error!void {
        const Args = @TypeOf(args);
        const S = struct {
            fn call(x: *Chart, a: Allocator, p: *const anyopaque) Failure!Data {
                return f(x, a, @as(*const Args, @ptrCast(@alignCast(p))).*);
            }
        };
        const j = try ch.job(args, S.call);
        errdefer ch.freeJob(j);
        j.question = try ch.answers.ask(command);
        j.keep = kept;
        ch.push(j);
    }

    /// As `ask`, for a question that takes long. `see(ch, args)` runs on the
    /// chart thread, and gives what the question needs, the handle too.
    /// `f(ch, arena, seen)` then runs on the thread of the questions. It must not
    /// change `ch`, and can fail only for memory. The handle stays open for it.
    pub fn askAside(ch: *Chart, command: []const u8, comptime see: anytype, args: anytype, comptime f: anytype) Allocator.Error!void {
        const Args = @TypeOf(args);
        const Seen = @typeInfo(@typeInfo(@TypeOf(see)).@"fn".return_type.?).error_union.payload;
        const S = struct {
            fn look(x: *Chart, a: Allocator, p: *const anyopaque) Failure!*const anyopaque {
                const seen = try a.create(Seen);
                seen.* = try see(x, @as(*const Args, @ptrCast(@alignCast(p))).*);
                return seen;
            }
            fn call(x: *Chart, a: Allocator, p: *const anyopaque) Failure!Data {
                const data: Allocator.Error!Data = f(x, a, @as(*const Seen, @ptrCast(@alignCast(p))).*);
                return data;
            }
        };
        const j = try ch.job(args, S.call);
        errdefer ch.freeJob(j);
        j.work.call.see = S.look;
        j.question = try ch.answers.ask(command);
        ch.push(j);
    }

    /// Moves the chart by points.
    pub fn pan(ch: *Chart, dx: f64, dy: f64) Allocator.Error!void {
        const j = try ch.gpa.create(Job);
        j.* = .{ .arena = .init(ch.gpa), .work = .{ .pan = .{ dx, dy } } };
        ch.push(j);
    }

    fn job(ch: *Chart, args: anytype, f: *const fn (*Chart, Allocator, *const anyopaque) Failure!Data) Allocator.Error!*Job {
        const j = try ch.gpa.create(Job);
        errdefer ch.gpa.destroy(j);
        j.* = .{ .arena = .init(ch.gpa), .work = undefined };
        errdefer j.arena.deinit();
        const p = try j.arena.allocator().create(@TypeOf(args));
        p.* = try copy(j.arena.allocator(), args);
        j.work = .{ .call = .{ .args = @ptrCast(p), .run = f } };
        return j;
    }

    fn push(ch: *Chart, j: *Job) void {
        {
            ch.lock.lockUncancelable(ch.io);
            defer ch.lock.unlock(ch.io);
            if (j.work == .pan) if (ch.last) |l| if (l.work == .pan) {
                l.work.pan[0] += j.work.pan[0];
                l.work.pan[1] += j.work.pan[1];
                return ch.freeJob(j);
            };
            if (ch.last) |l| l.next = j else ch.first = j;
            ch.last = j;
        }
        ch.due.signal(ch.io);
    }

    fn freeJob(ch: *Chart, j: *Job) void {
        j.arena.deinit();
        ch.gpa.destroy(j);
    }

    fn dropJobs(ch: *Chart, jobs: ?*Job) void {
        var next = jobs;
        while (next) |j| {
            next = j.next;
            if (j.keep and ch.closes) {
                ch.do(j);
                continue;
            }
            if (j.question) |q| ch.answers.fail(q, "the chart is closed");
            ch.freeJob(j);
        }
    }

    // ---- For a job ----------------------------------------------------------

    /// The chart, for a question.
    pub fn handle(ch: *Chart) Failure!*c.Handle {
        return ch.h orelse ch.fail("no chart is open");
    }

    /// The answer of a question that did not work. `message` is static, or in
    /// the arena of the question.
    pub fn fail(ch: *Chart, message: []const u8) Failure {
        ch.message = message;
        return error.Fail;
    }

    /// The reason of `failed` on a computer that can draw no chart. The app looks
    /// for these words (app/nodraw.tcl).
    const no_graphics = "no graphics";

    /// Opens `paths`. When only new files come to the open ones, they come to the
    /// chart that is there: another chart starts the plugins again, and then each
    /// ship and each alarm is gone until the ship reports once more. When a chart
    /// does not open, the old one stays. The files after the first `near` open behind
    /// the picture, and come to it when they are ready.
    pub fn open(ch: *Chart, all: []const [:0]const u8, near: usize) void {
        const paths = all[0..near];
        const far = all[near..];
        ch.now.status = .opening;
        ch.now.reason_len = 0;
        ch.publish();
        const a = ch.gpa;
        if (ch.addFiles(all, near) catch return ch.refuse("out of memory")) {
            ch.asks_languages = true;
            ch.now.status = .open;
            ch.now.opens += 1;
            return;
        }
        const names = a.alloc([*:0]const u8, paths.len) catch return ch.refuse("out of memory");
        defer a.free(names);
        for (paths, names) |p, *n| n.* = p.ptr;
        const why = if (paths.len == 1) "the chart did not open" else "the charts did not open";
        const new = ch.surface.open(ch.surface.ctx, names, ch.size) orelse
            return ch.refuse(if (ch.draws()) why else no_graphics);
        // The core skips a file that it cannot read, and opens with none.
        if (paths.len > 0 and ch.api.charts_count(new) == 0) {
            ch.shut(new);
            return ch.refuse(why);
        }
        // The old one goes after the new one is there, so the graphics device
        // never has to end and start again (lookout-marine#98).
        if (ch.h) |old| ch.shut(old);
        ch.h = new;
        ch.now.cores += 1;
        ch.forgetFiles();
        // With no memory for the names the next chart opens as a new one.
        for (paths) |p| ch.noteFile(p) catch {
            ch.forgetFiles();
            break;
        };
        ch.alerts_seq = null;
        ch.guests.forget();
        ch.api.set_wake(new, wake, ch);
        // Before the plugins load, so each starts with the settings of the person
        // and not with its defaults.
        ch.restorePlugins(new);
        // With none the chart still works, so this is no reason to fail.
        // The ones of the app come first, so an installed one never takes the
        // place of one of them.
        if (ch.plugins) |dir| _ = ch.api.plugins_load(new, dir.ptr);
        _ = ch.api.plugins_load_installed(new);
        ch.resize(ch.size);
        // Before the view: with no other chart, the pictures say where to look.
        ch.pictures.start(ch, new);
        ch.showWaiting(new);
        ch.noaa.mark(ch, new);
        var v: c.View = .{};
        ch.api.default_view(new, &v);
        ch.api.set_view(new, &v);
        // The core goes to the last place, and it writes the place and the
        // settings when they change. The chart before has written its own when
        // it closed.
        if (ch.store) |s| ch.api.set_store(new, s);
        ch.showMariner();
        ch.showFont();
        ch.readLanguages(new);
        ch.online.opened(ch, new);
        ch.addBehind(new, far) catch return ch.refuse("out of memory");
        ch.now.status = .open;
        ch.now.opens += 1;
        ch.now.ready = true;
    }

    fn addBehind(ch: *Chart, h: *c.Handle, paths: []const [:0]const u8) Allocator.Error!void {
        if (paths.len == 0) return;
        const names = try ch.gpa.alloc([*:0]const u8, paths.len);
        defer ch.gpa.free(names);
        for (paths, names) |p, *n| n.* = p.ptr;
        if (ch.api.charts_add_behind(h, names.ptr, names.len) != 0) return error.OutOfMemory;
        for (paths) |p| ch.noteFile(p) catch {
            ch.forgetFiles();
            break;
        };
    }

    /// With no memory for it they come with the others.
    pub fn sooner(ch: *Chart, paths: []const [:0]const u8) void {
        const h = ch.h orelse return;
        const names = ch.gpa.alloc([*:0]const u8, paths.len) catch return;
        defer ch.gpa.free(names);
        for (paths, names) |p, *n| n.* = p.ptr;
        _ = ch.api.charts_sooner(h, names.ptr, names.len);
    }

    /// Gives the files of `paths` that are not open yet to the open chart. False when
    /// one of the open files must go or was made again, and when nothing is new.
    fn addFiles(ch: *Chart, paths: []const [:0]const u8, near: usize) Allocator.Error!bool {
        const h = ch.h orelse return false;
        const a = ch.gpa;
        var new: std.StringArrayHashMapUnmanaged([:0]const u8) = .empty;
        defer new.deinit(a);
        var far: std.StringArrayHashMapUnmanaged([:0]const u8) = .empty;
        defer far.deinit(a);
        var stay: std.StringHashMapUnmanaged(void) = .empty;
        defer stay.deinit(a);
        for (paths, 0..) |p, i| {
            const was = ch.files.get(p) orelse {
                if (i < near) try new.put(a, p, p) else if (!new.contains(p)) try far.put(a, p, p);
                continue;
            };
            if (!std.meta.eql(was, ch.stamp(p))) return false;
            try stay.put(a, p, {});
        }
        if (new.count() + far.count() == 0 or stay.count() < ch.files.count()) return false;
        const names = try a.alloc([*:0]const u8, new.count());
        defer a.free(names);
        for (new.values(), names) |p, *n| n.* = p.ptr;
        const before = ch.api.charts_count(h);
        if (names.len > 0) _ = ch.api.charts_add(h, names.ptr, names.len);
        // None of them is a chart. A new chart says what is wrong.
        if (before == 0 and names.len > 0 and ch.api.charts_count(h) == 0) return false;
        for (new.values()) |p| ch.noteFile(p) catch {
            ch.forgetFiles();
            break;
        };
        try ch.addBehind(h, far.values());
        return true;
    }

    fn stamp(ch: *Chart, path: []const u8) ?Stamp {
        const st = std.Io.Dir.cwd().statFile(ch.io, path, .{}) catch return null;
        return .{ .size = st.size, .mtime = st.mtime.nanoseconds };
    }

    fn noteFile(ch: *Chart, path: [:0]const u8) Allocator.Error!void {
        if (ch.files.contains(path)) return;
        const name = try ch.gpa.dupe(u8, path);
        errdefer ch.gpa.free(name);
        try ch.files.put(ch.gpa, name, ch.stamp(path));
    }

    fn forgetFiles(ch: *Chart) void {
        var it = ch.files.keyIterator();
        while (it.next()) |name| ch.gpa.free(name.*);
        ch.files.clearRetainingCapacity();
    }

    /// Gives each plugin the settings that the person chose before. A plugin
    /// that is not there keeps its settings in the file.
    fn restorePlugins(ch: *Chart, h: *c.Handle) void {
        const store = ch.store orelse return;
        var n: usize = 0;
        const ids = ch.api.store_keys(store, c.store_plugins, &n) orelse return;
        for (ids[0..n]) |id| ch.restorePlugin(h, id orelse continue);
    }

    /// Gives one plugin its settings of before, also when it loads only later.
    pub fn restorePlugin(ch: *Chart, h: *c.Handle, id: [*:0]const u8) void {
        const json = ch.api.store_text(ch.store orelse return, c.store_plugins, id) orelse return;
        _ = ch.api.config_saved(h, id, json);
    }

    /// Gives the settings to the chart that is open.
    pub fn showMariner(ch: *Chart) void {
        const h = ch.h orelse return;
        var m: c.Mariner = .{};
        ch.api.get_mariner(h, &m);
        mariner.copy(&m, &ch.mariner);
        ch.api.set_mariner(h, &m);
        ch.showBoat(h);
        ch.api.follow_foot(h, ch.foot);
    }

    /// Gives the core the boat, for the alarm of the sounder. With no draft of the
    /// person, it is the small boat that the core starts with, so that shallow water
    /// is not quiet.
    fn showBoat(ch: *Chart, h: *c.Handle) void {
        var p: c.DepthPlan = .{};
        ch.api.depth_plan(ch.boat[0], ch.boat[1], ch.mariner.depth_unit, &p);
        ch.api.set_boat(h, p.draft_m, p.clearance_m, @intFromBool(ch.boat[0] != 0));
    }

    /// Gives the font to the chart that is open.
    pub fn showFont(ch: *Chart) void {
        const h = ch.h orelse return;
        const b = ch.font orelse return ch.api.set_fallback_font(h, null, 0);
        ch.api.set_fallback_font(h, b.ptr, b.len);
    }

    /// The languages change only when charts come.
    fn readLanguages(ch: *Chart, h: *c.Handle) void {
        ch.asks_languages = false;
        ch.now.language_count = 0;
        var n: usize = 0;
        const codes = ch.api.chart_languages(h, &n) orelse return;
        for (codes[0..n]) |code| {
            const t = std.mem.span(code orelse continue);
            if (t.len != 3 or ch.now.language_count == state.max_languages) continue;
            ch.now.languages[ch.now.language_count] = .{ t[0], t[1], t[2], 0 };
            ch.now.language_count += 1;
        }
    }

    /// False when this computer cannot draw a chart at all, as with no driver for
    /// its graphics. The core opens with no chart on each one that can.
    fn draws(ch: *Chart) bool {
        if (ch.h != null) return true;
        const none = ch.surface.open(ch.surface.ctx, &.{}, ch.size) orelse return false;
        ch.shut(none);
        return true;
    }

    fn refuse(ch: *Chart, why: []const u8) void {
        ch.now.status = .failed;
        ch.now.opens += 1;
        ch.now.setReason(why);
    }

    fn shut(ch: *Chart, h: *c.Handle) void {
        ch.restAsides();
        if (ch.surface.close) |f| f(ch.surface.ctx, h);
        ch.api.close(h);
    }

    pub fn close(ch: *Chart) void {
        if (ch.h) |h| ch.shut(h);
        ch.h = null;
        ch.forgetFiles();
        ch.alerts_seq = null;
        ch.guests.forget();
        const pins = ch.now.pin_count;
        ch.now = .{ .opens = ch.now.opens, .cores = ch.now.cores, .pin_count = pins, .pins = ch.now.pins };
    }

    pub fn resize(ch: *Chart, size: Size) void {
        ch.size = size;
        const h = ch.h orelse return;
        ch.api.set_pixel_density(h, size.density);
        _ = ch.api.resize(h, size.w, size.h);
    }

    // ---- The thread ---------------------------------------------------------

    const Taken = struct { jobs: ?*Job, quit: bool, woken: bool };
    /// When to wake with no job.
    const Until = union(enum) { none, never, at: i64 };

    /// The jobs that wait. With none, sleeps until one comes or until the time.
    fn take(ch: *Chart, until: Until) Taken {
        ch.lock.lockUncancelable(ch.io);
        defer ch.lock.unlock(ch.io);
        while (ch.first == null and !ch.quit and !ch.woken) switch (until) {
            .none => break,
            .never => ch.due.waitUncancelable(ch.io, &ch.lock),
            .at => |t| {
                const left = t - ch.clock();
                if (left <= 0) break;
                ch.due.waitTimeout(ch.io, &ch.lock, .{ .duration = .{ .raw = .fromMilliseconds(left), .clock = .awake } }) catch {};
            },
        };
        const jobs = ch.first;
        ch.first = null;
        ch.last = null;
        defer ch.woken = false;
        return .{ .jobs = jobs, .quit = ch.quit, .woken = ch.woken };
    }

    /// The core calls this from a thread of its own.
    pub fn wake(user: ?*anyopaque) callconv(.c) void {
        const ch: *Chart = @ptrCast(@alignCast(user.?));
        {
            ch.lock.lockUncancelable(ch.io);
            defer ch.lock.unlock(ch.io);
            ch.woken = true;
        }
        ch.due.signal(ch.io);
    }

    /// The clock of `Reading.at`. From any thread.
    pub fn clock(ch: *Chart) i64 {
        return std.Io.Clock.awake.now(ch.io).toMilliseconds();
    }

    /// The thread of the questions that take long.
    fn runAsides(ch: *Chart) void {
        // On one core a frame would share its time with a question. On Linux the
        // number 0 is this thread alone.
        if (@import("builtin").os.tag == .linux) _ = setpriority(0, 0, 10);
        const s = &ch.asides;
        ch.lock.lockUncancelable(ch.io);
        defer ch.lock.unlock(ch.io);
        while (true) {
            const j = s.first orelse {
                s.done.signal(ch.io);
                if (s.quit) return;
                s.due.waitUncancelable(ch.io, &ch.lock);
                continue;
            };
            s.first = j.next;
            if (j.next == null) s.last = null;
            s.works = true;
            ch.lock.unlock(ch.io);
            ch.reply(j);
            ch.freeJob(j);
            ch.lock.lockUncancelable(ch.io);
            s.works = false;
        }
    }

    extern "c" fn setpriority(which: c_int, who: c_uint, prio: c_int) c_int;

    /// Gives the question to its thread. With no thread, the frame waits.
    fn aside(ch: *Chart, j: *Job) void {
        const s = &ch.asides;
        if (s.thread == null) {
            ch.reply(j);
            return ch.freeJob(j);
        }
        {
            ch.lock.lockUncancelable(ch.io);
            defer ch.lock.unlock(ch.io);
            j.next = null;
            if (s.last) |l| l.next = j else s.first = j;
            s.last = j;
        }
        s.due.signal(ch.io);
    }

    /// Waits until no question reads the chart.
    fn restAsides(ch: *Chart) void {
        const s = &ch.asides;
        ch.lock.lockUncancelable(ch.io);
        defer ch.lock.unlock(ch.io);
        while (s.first != null or s.works) s.done.waitUncancelable(ch.io, &ch.lock);
    }

    /// The end of the app: a question that did not begin gets no answer from the
    /// chart.
    fn endAsides(ch: *Chart) void {
        const s = &ch.asides;
        ch.lock.lockUncancelable(ch.io);
        const jobs = s.first;
        s.first = null;
        s.last = null;
        s.quit = true;
        ch.lock.unlock(ch.io);
        s.due.signal(ch.io);
        ch.dropJobs(jobs);
        if (s.thread) |t| t.join();
        s.thread = null;
    }

    /// The chart says where one of the library is not ready.
    fn showWaiting(ch: *Chart, h: *c.Handle) void {
        var arena: std.heap.ArenaAllocator = .init(ch.gpa);
        defer arena.deinit();
        const areas = ch.library.waiting(arena.allocator()) catch return;
        ch.api.set_waiting(h, areas.ptr, areas.len);
    }

    fn run(ch: *Chart) void {
        ch.asides.thread = std.Thread.spawn(.{}, runAsides, .{ch}) catch null;
        var until: Until = .never;
        // The end of the least time between two frames.
        var free_at: i64 = std.math.minInt(i64);
        ch.library.open();
        // What an earlier run did not finish goes on with no word of a screen.
        if (ch.library.queue.items.len > 0) until = .{ .at = ch.clock() };
        defer ch.library.close();
        ch.noaa.open(ch);
        defer ch.noaa.close(ch);
        defer ch.online.close(ch);
        while (true) {
            const t = ch.take(until);
            if (t.quit) {
                ch.closes = true;
                ch.dropJobs(t.jobs);
                ch.closes = false;
                break;
            }
            var next = t.jobs;
            while (next) |j| {
                next = j.next;
                ch.do(j);
            }
            const look: Until = if (ch.library.step()) |ms| .{ .at = ch.clock() + ms } else .never;
            ch.noaa.step(ch);
            ch.online.step(ch);
            if (ch.library.moved) if (ch.h) |h| {
                ch.pictures.sync(ch, h) catch {};
                ch.showWaiting(h);
            };
            ch.library.moved = false;
            if (t.jobs != null or t.woken) if (ch.h) |h| ch.api.frame_kick(h);
            if (ch.h != null and ch.clock() < free_at) {
                until = .{ .at = free_at };
                continue;
            }
            const began = ch.clock();
            until = ch.frame();
            free_at = began + ch.surface.frame_ms;
            if (until == .none) until = .{ .at = free_at };
            if (look == .at and (until == .never or look.at < until.at)) until = look;
            if (until == .never and ch.noaa.wake() != std.math.maxInt(i64)) until = .{ .at = ch.noaa.wake() };
        }
        ch.endAsides();
        if (ch.h) |h| ch.shut(h);
        ch.h = null;
    }

    fn do(ch: *Chart, j: *Job) void {
        switch (j.work) {
            .pan => |d| if (ch.h) |h| ch.api.pan_logical(h, @floatCast(d[0]), @floatCast(d[1])),
            .call => |*k| if (k.see) |see| {
                if (see(ch, j.arena.allocator(), k.args)) |seen| {
                    k.args = seen;
                    return ch.aside(j);
                } else |e| ch.refuseAnswer(j.question.?, e);
            } else if (j.question == null) {
                _ = k.run(ch, j.arena.allocator(), k.args) catch {};
            } else ch.reply(j),
        }
        ch.freeJob(j);
    }

    /// Answers the question of a job. From the thread that did it.
    fn reply(ch: *Chart, j: *Job) void {
        const q = j.question.?;
        const k = j.work.call;
        if (k.run(ch, q.arena.allocator(), k.args)) |data| ch.answers.ok(q, data) else |e| ch.refuseAnswer(q, e);
    }

    fn refuseAnswer(ch: *Chart, q: *answer.Question, e: Failure) void {
        ch.answers.fail(q, switch (e) {
            error.Fail => ch.message,
            error.OutOfMemory => "out of memory",
        });
    }

    /// The longest time that the app waits for a chart in new colors
    const scheme_ms = 2000;

    /// One step of the frame loop. `.none` asks for the next frame at once.
    fn frame(ch: *Chart) Until {
        const h = ch.h orelse {
            ch.publish();
            return .never;
        };
        var f: c.Frame = undefined;
        ch.api.frame_next(h, &f);
        ch.now.building = f.building != 0;
        if (ch.asks_languages and !ch.now.building) ch.readLanguages(h);
        const next: Until = switch (f.verdict) {
            .render => switch (ch.surface.draw(ch.surface.ctx, h, ch.size)) {
                .drawn => .none,
                .later => .{ .at = ch.clock() + 16 },
                .busy => .{ .at = ch.clock() + 4 },
                .hidden => .never,
            },
            // 0 is the next picture of the screen.
            .wait => .{ .at = ch.clock() + if (f.wait_ms > 0) f.wait_ms else 16 },
            .idle, _ => .never,
        };
        ch.publish();
        if (ch.now.scheme == ch.scheme) return next;
        const end = ch.scheme_at + scheme_ms;
        return switch (next) {
            .none => next,
            .never => .{ .at = end },
            .at => |t| .{ .at = @min(t, end) },
        };
    }

    /// Copies the state for the main thread, and says what changed.
    fn publish(ch: *Chart) void {
        const s = &ch.now;
        if (ch.h) |h| {
            const api = ch.api;
            api.get_view(h, &s.view);
            s.scale = api.scale_denominator(h);
            s.overscale = api.overscale(h);
            s.finer = api.finer_zoom(h);
            s.withdrawn = api.withdrawn(h) != 0;
            s.refused = api.charts_refused(h);
            s.waiting = api.charts_waiting(h);
            s.faults = api.chart_faults(h);
            const want: c_int = @intCast(ch.mariner.scheme);
            if (ch.scheme != want) ch.scheme_at = ch.clock();
            ch.scheme = want;
            const has = api.scheme_shown(h);
            s.scheme = if (has != want and ch.clock() - ch.scheme_at >= scheme_ms) want else has;
            s.follow = mode(api.follow_active(h));
            s.courseup = mode(api.course_up_active(h));
            s.fix = switch (api.own_ship(h, &s.lon, &s.lat)) {
                2 => .live,
                1 => .lost,
                else => .none,
            };
            ch.pictures.read(ch, h, &s.pictures);
            const time = ch.clock();
            for (&ch.paths, &s.values) |*p, *out| {
                if (p[0] == 0) continue;
                var v: f64 = 0;
                var age: f64 = 0;
                const fix = api.boat_value(h, @ptrCast(p), &v, &age);
                out.* = .{
                    .fix = switch (fix) {
                        2 => .live,
                        1 => .lost,
                        else => .none,
                    },
                    .value = if (std.math.isFinite(v)) v else null,
                    .at = if (std.math.isFinite(age)) time - std.math.lossyCast(i64, age * 1000) else null,
                };
            }
            for (ch.places[0..s.pin_count], s.pins[0..s.pin_count]) |p, *out| {
                var x: f32 = 0;
                var y: f32 = 0;
                api.geo_to_screen(h, p.lon, p.lat, &x, &y);
                out.* = .{ .id = p.id, .x = x, .y = y };
            }
        }
        const old = ch.shared.get();
        var set = old.changes(s);
        set.LookoutAlerts = ch.readAlerts() catch false;
        if (ch.h) |h| {
            set.LookoutGuests = ch.guests.read(ch.api, h);
            set.LookoutShips = ch.guests.readShips(ch.api, h);
        }
        // Also with no event: the times of the numbers.
        if (!std.meta.eql(old, s.*)) ch.shared.put(s);
        if (@as(u32, @bitCast(set)) != 0) ch.answers.changed(set);
    }

    /// Reads the alerts when they changed, and says if they did.
    fn readAlerts(ch: *Chart) Allocator.Error!bool {
        const none = 0;
        const h = ch.h orelse {
            if (ch.alerts_seq == none) return false;
            ch.alerts_seq = none;
            const had = ch.alerts.list.len > 0;
            ch.alerts.deinit();
            return had;
        };
        // Null with no plugins.
        const r = ch.api.alerts_read(h);
        defer if (r) |x| ch.api.alerts_free(x);
        const seq = if (r) |x| ch.api.alerts_seq(x) else none;
        if (ch.alerts_seq == seq) return false;
        var arena: std.heap.ArenaAllocator = .init(ch.gpa);
        errdefer arena.deinit();
        const a = arena.allocator();
        var n: usize = 0;
        const all: []const *const c.Alert = if (r) |x| (if (ch.api.alerts_all(x, &n)) |p| p[0..n] else &.{}) else &.{};
        const out = try a.alloc(Data, all.len);
        var lon: f64 = 0;
        var lat: f64 = 0;
        var age: f64 = 0;
        for (all, out) |x, *o| o.* = .{
            .dict = try a.dupe(Data.Field, &.{
                .{ "id", .{ .int = @bitCast(x.id) } },
                .{
                    "severity",
                    .{
                        .text = switch (x.severity) {
                            .notice => "notice",
                            .warning => "warning",
                            // One that this app does not know is loud.
                            .alarm, _ => "alarm",
                        },
                    },
                },
                .{ "title", try text(a, x.title) },
                .{ "body", try text(a, x.body) },
                .{ "plugin", try text(a, x.plugin) },
                .{ "raised", .{ .int = @divFloor(x.raised, 1000) } },
                .{ "ended", .{ .int = @divFloor(x.ended, 1000) } },
                .{ "acknowledged", .{ .int = @intFromBool(x.acknowledged != 0) } },
                // If `alert show` finds a vessel
                .{ "place", .{ .int = ch.api.alert_place(h, x.id, &lon, &lat, &age) } },
            }),
        };
        // Only this thread writes the list, so it can read it with no lock.
        const same = out.len == 0 and ch.alerts.list.len == 0;
        ch.alerts.put(&arena, out);
        ch.alerts_seq = seq;
        return !same;
    }

    /// A copy of a text of the core, in the arena `a`.
    pub fn text(a: Allocator, t: c.Text) Allocator.Error!Data {
        return .{ .text = try a.dupe(u8, std.mem.span(t orelse return .{ .text = "" })) };
    }

    fn mode(v: c_int) state.Mode {
        return switch (v) {
            0 => .off,
            1 => .on,
            else => .waiting,
        };
    }
};

/// A copy of `v` with each text and each list in it. A pointer to anything
/// else does not compile: a job must not read memory of another thread.
fn copy(a: Allocator, v: anytype) Allocator.Error!@TypeOf(v) {
    const T = @TypeOf(v);
    switch (@typeInfo(T)) {
        .int, .float, .bool, .@"enum", .void => return v,
        .optional => return if (v) |x| try copy(a, x) else null,
        .array => {
            var out: T = undefined;
            for (v, &out) |x, *o| o.* = try copy(a, x);
            return out;
        },
        .@"struct" => |s| {
            var out: T = undefined;
            inline for (s.field_names) |name| @field(out, name) = try copy(a, @field(v, name));
            return out;
        },
        .pointer => |p| {
            if (p.size != .slice) @compileError("a job must not have a pointer: " ++ @typeName(T));
            const out = if (comptime std.meta.sentinel(T) != null)
                try a.allocSentinel(p.child, v.len, comptime std.meta.sentinel(T).?)
            else
                try a.alloc(p.child, v.len);
            for (v, out) |x, *o| o.* = try copy(a, x);
            return out;
        },
        else => @compileError("a job cannot have a " ++ @typeName(T)),
    }
}

test {
    _ = @import("chart_test.zig");
    _ = @import("areas/setup.zig");
    _ = @import("disk.zig");
    _ = @import("driver.zig");
    _ = @import("heap.zig");
}
