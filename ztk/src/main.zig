//! The new app: the start and the end of its parts, in the right order.
//!
//!     lookout ?CHART ...?
//!     lookout SCRIPT.tcl ?ARGUMENT ...?
//!
//! The first form runs `app/main.tcl` beside the program. A script has
//! `lookout::`, the widgets of ztk, and the commands for files, so it can
//! `source` the other files of the app. `ZTK_HEADLESS=1` runs it with no
//! display, and `LOOKOUT_COPY=1` copies each frame of the chart (`surface.zig`).
//!
//! An iPhone or iPad has no command line. The app opens `app/first.pmtiles` when
//! it has that chart, and `ztk bundle` puts the plugins into `app/plugins`.

const std = @import("std");
const builtin = @import("builtin");
const ztk = @import("ztk");
const ztcl = @import("ztcl");
const c = @import("c.zig");
const answer = @import("answer.zig");
const chart = @import("chart.zig");
const command = @import("command.zig");
const disk = @import("disk.zig");
const nearby = @import("nearby.zig");
const sound = @import("sound.zig");
const surface = @import("surface.zig");
const view = @import("view.zig");

fn now(_: ?*anyopaque) i64 {
    return std.Io.Clock.awake.now(ui.app.io.?).toMicroseconds();
}
fn sleep(_: ?*anyopaque, micros: i64) void {
    ui.app.io.?.sleep(.fromMicroseconds(micros), .awake) catch {};
}

/// Where the scripts can connect to. An online chart can be on any server, also
/// on one of the boat.
const net = "any";

var ui: ztk.Ui = undefined;
var answers: answer.Answers = undefined;
var ch: chart.Chart = undefined;
var screen: surface.Screen = undefined;
/// The drain that ztk had before.
var next_drain: ?*const fn (*ztk.App) bool = null;

const ios = builtin.os.tag == .ios;

/// The `Io` that Zig gives a program does not compile for iOS. ztk has one, and
/// starts UIKit, which calls the program back on its main thread. This is the
/// start of the program of ztk (`src/main.zig` there).
pub const main = if (ios) mainPhone else start;
pub const std_options_debug_io: std.Io = if (ios) ztcl.procio.libc_io else std.Options.debug_threaded_io.?.io();
var phone: std.process.Init.Minimal = undefined;

fn mainPhone(minimal: std.process.Init.Minimal) void {
    phone = minimal;
    ztk.uikit.run(startPhone);
}

fn startPhone() u8 {
    const gpa = std.heap.c_allocator;
    var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
    var env = std.process.Environ.createMap(phone.environ, gpa) catch return 1;
    start(.{ .minimal = phone, .arena = &arena, .gpa = gpa, .io = ztcl.procio.libc_io, .environ_map = &env, .preopens = .empty }) catch |e| {
        std.debug.print("lookout: {s}\n", .{@errorName(e)});
        return 1;
    };
    return 0;
}

fn start(init: std.process.Init) !void {
    const gpa = init.gpa;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const a = init.arena.allocator();
    // The call gives the program the app slot of ztcl, which `ztk bundle
    // --runner` of `zig build package` needs to give the Windows program its
    // icon, its version, and no console window. The app stays in app/.
    if (builtin.os.tag == .windows) _ = try ztk.appbin.own(init.io, a);
    const own = args.len > 1 and std.mem.endsWith(u8, args[1], ".tcl");
    var rest = args[@min(if (own) @as(usize, 2) else 1, args.len)..];
    // A phone has no command line.
    if (ios and rest.len == 0) if (try beside(init.io, a, "app/first.pmtiles")) |first| {
        rest = try a.dupe([:0]const u8, &.{first});
    };
    const path = if (own) args[1] else try beside(init.io, a, "app/main.tcl") orelse {
        std.debug.print("lookout: the folder app is not beside the program\n", .{});
        std.process.exit(1);
    };
    const script = std.Io.Dir.cwd().readFileAlloc(init.io, path, a, .limited(16 << 20)) catch |e| {
        std.debug.print("lookout: cannot read {s}: {s}\n", .{ path, @errorName(e) });
        std.process.exit(1);
    };

    screen = .{ .gpa = gpa, .io = init.io, .wake = wake };
    // After ui.deinit: the widget of the chart gives its pixels back to the
    // screen when it ends.
    defer screen.deinit();
    try ui.init(gpa, .{
        .io = init.io,
        .environ_map = init.environ_map,
        .platform = if (ios) (try ztk.uikit.UIKit.init(gpa)).platform() else null,
    });
    defer ui.deinit();
    // A test with no display on a screen with more than one pixel for a point,
    // as each phone and most new computers have.
    if (init.environ_map.get("ZTK_HEADLESS") != null) if (init.environ_map.get("ZTK_SCALE")) |v| {
        if (ui.app.window) |w| w.scale = try std.fmt.parseFloat(f32, v);
    };
    ui.it.output = .{ .ctx = null, .write = write, .err = write };
    ui.app.on_exit = exit;
    // ztk starts a Zig program with no motion, for the pictures of a test. This is
    // an app: without this line no transition and no animation of it runs.
    ui.app.animations = init.environ_map.get("ZTK_NO_ANIMATION") == null;
    ui.it.hosts.event = .{ .now = now, .sleep = sleep };
    // For the key of the record of the plugins (app/guest/record.tcl).
    ui.it.hosts.random = .{ .fill = entropy };
    // The scripts are a part of the app. Text from a chart, a plugin, or the
    // network never runs as one.
    const Can = ztcl.interp.Capability;
    try ui.it.allow(@backingInt(Can.file) | @backingInt(Can.channels) | @backingInt(Can.package) | @backingInt(Can.socket) | @backingInt(Can.event) | @backingInt(Can.thread) | @backingInt(Can.random) | @backingInt(Can.launch) | sound.capability | nearby.capability);
    // For the thread of a download (app/net.tcl), which has the event loop of
    // ztcl. The window keeps the one of ztk.
    try ztk.loop.register(ui.app);
    // A plugin gets a window of its own with `load {} Tk`. The `load` of ztcl, which
    // came with the capability `package`, has no Tk.
    try ui.it.register("load", ztk.tkload.cmdLoad);
    ui.it.hosts.net = (try ztcl.sock.parsePolicy(a, net)).?;
    sound.open(&ui.it, gpa);
    nearby.open(&ui.it);
    try ztcl.fsroot.setHost(&ui.it);
    ui.it.script_name = path;
    answers = .{ .gpa = gpa, .io = init.io, .wake = wake, .send = send, .run = run };
    defer answers.deinit();
    next_drain = ui.app.inbox_drain;
    ui.app.inbox_drain = drain;
    // The chart thread can send at any time, so a wait never ends as one
    // that no event can end.
    ui.app.inbox_sources += 1;

    // The snapshot of ztk draws with the CPU and has a hole for a texture, and
    // a test with no display takes pictures with it.
    if (init.environ_map.get("LOOKOUT_COPY") != null or init.environ_map.get("ZTK_HEADLESS") != null) screen.share = false;
    const words = try ui.it.alloc().alloc(ztcl.Value, rest.len);
    for (rest, words) |t, *w| w.* = .{ .str = t };
    try ui.it.setVar("argv", try ztcl.value.newList(ui.it.alloc(), words));
    const dir = try settings(init.environ_map, a);
    if (dir) |d| try ui.it.setVar("folder", .{ .str = d });
    if (!own and !ios and init.environ_map.get("LOOKOUT_MULTI") == null) if (dir) |d| if (try given(init.io, a, d)) return;
    const store: ?*c.Store = if (dir) |d| c.lookout_store_open(d) else null;
    ch = .{
        .gpa = gpa,
        .io = init.io,
        .api = &c.core,
        .surface = screen.surface(view.arrive, view.motion),
        .answers = &answers,
        .shared = .{ .io = init.io },
        .alerts = .{ .gpa = gpa, .io = init.io },
        .guests = .{ .gpa = gpa, .io = init.io },
        .plugins = try beside(init.io, a, if (ios) "app/plugins" else "plugins"),
        .store = store,
        .library = .{
            .gpa = gpa,
            .io = init.io,
            .answers = &answers,
            .api = &c.library,
            .root = try charts(init.environ_map, a),
            .store = store,
            .sets_list = .{ .gpa = gpa, .io = init.io },
            .paths_list = .{ .gpa = gpa, .io = init.io },
            .progress = .{ .gpa = gpa, .io = init.io },
        },
        .noaa = .{ .api = &c.noaa, .folder = try downloads(init.environ_map, a), .state = .{ .gpa = gpa, .io = init.io } },
        .online = .{ .state = .{ .gpa = gpa, .io = init.io } },
    };
    if (store) |s| ch.remembers = c.lookout_store_has(s, c.store_view, "zoom") != 0;
    @import("areas/mariner.zig").recall(&ch);
    @import("areas/setup.zig").recall(&ch);
    view.ch = &ch;
    view.screen = &screen;
    try view.register(ui.app);
    command.app = .{ .chart = &ch, .answers = &answers };
    try ui.app.it.register("lookout::chart", @import("areas/chart.zig").run);
    try ui.app.it.register("lookout::pick", @import("areas/pick.zig").run);
    try ui.app.it.register("lookout::marker", @import("areas/marker.zig").run);
    try ui.app.it.register("lookout::boat", @import("areas/boat.zig").run);
    try ui.app.it.register("lookout::alert", @import("areas/alert.zig").run);
    try ui.app.it.register("lookout::guest", @import("areas/guest.zig").run);
    try ui.app.it.register("lookout::library", @import("areas/library.zig").run);
    try ui.app.it.register("lookout::noaa", @import("areas/noaa.zig").run);
    try ui.app.it.register("lookout::online", @import("areas/online.zig").run);
    try ui.app.it.register("lookout::raster", @import("areas/raster.zig").run);
    try ui.app.it.register("lookout::plugin", @import("areas/plugin.zig").run);
    try ui.app.it.register("lookout::mariner", @import("areas/mariner.zig").run);
    try ui.app.it.register("lookout::setup", @import("areas/setup.zig").run);
    try ui.app.it.register("lookout::build", build);
    try ui.app.it.register("lookout::font", @import("areas/font.zig").run);
    try ui.app.it.register("lookout::format", @import("areas/format.zig").run);
    try ui.app.it.register("lookout::parse", @import("areas/format.zig").read);
    try ch.start();
    defer end();

    ui.app.runScript(script) catch {
        std.debug.print("{s}\n", .{ui.lastError()});
        exit(1);
    };
    try ui.run();
}

/// Whether an app that is open took the files of this start, see single.tcl.
/// A fault there is no reason to open no window.
fn given(io: std.Io, a: std.mem.Allocator, dir: [:0]const u8) !bool {
    const path = try beside(io, a, "app/single.tcl") orelse return false;
    var secret: [16]u8 = undefined;
    io.randomSecure(&secret) catch return false;
    const word = try a.dupe(u8, &std.fmt.bytesToHex(secret, .lower));
    try ui.it.setVar("word", .{ .str = word });
    try ui.it.setVar("single", .{ .str = path });
    const first = ui.it.eval("source $single; single::first $folder $word $argv") catch |e| {
        std.debug.print("lookout: no search for an open window: {s}\n", .{@errorName(e)});
        return false;
    };
    if (std.mem.eql(u8, try ui.it.str(first), "0")) return true;
    door = .{ .path = try std.fs.path.joinZ(a, &.{ dir, "window" }), .word = word };
    return false;
}

fn entropy(_: ?*anyopaque, buf: []u8) bool {
    ui.app.io.?.randomSecure(buf) catch return false;
    return true;
}

/// The file with the port and the word of this app, see single.tcl.
var door: ?struct { path: [:0]const u8, word: []const u8 } = null;

/// Takes the file away, if it is not that of a later app.
fn close() void {
    const d = door orelse return;
    var buf: [256]u8 = undefined;
    const io = ui.app.io.?;
    const text = std.Io.Dir.cwd().readFile(io, d.path, &buf) catch return;
    if (std.mem.indexOf(u8, text, d.word) != null) std.Io.Dir.cwd().deleteFile(io, d.path) catch {};
}

/// `lookout::build`: the version, and the day and the commit of the source, such as
/// "1.0.0 (2027-01-02, 3f9889b)" or "Build of 2027-01-02, 3f9889b", or nothing.
fn build(it: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 1) return it.wrongArgs("lookout::build");
    return .{ .str = std.mem.trim(u8, @embedFile("build.txt"), " \r\n") };
}

/// The path of `name` in the folder of the program, or null if it is not there.
/// The app of a Mac has its files in Contents/Resources, beside the folder of the
/// program, because a signature wants only programs in Contents/MacOS.
fn beside(io: std.Io, a: std.mem.Allocator, name: []const u8) !?[:0]const u8 {
    const own = try std.process.executableDirPathAlloc(io, a);
    const folders: []const []const u8 = if (builtin.os.tag == .macos) &.{ "", "../Resources" } else &.{""};
    for (folders) |f| {
        const path = try std.fs.path.joinZ(a, &.{ own, f, name });
        if (disk.exists(io, path)) return path;
    }
    return null;
}

/// The folder of `settings.json`. This one and `charts` are those of the old
/// app, so a person keeps the settings and the charts. Null when the system
/// names no folder.
fn settings(env: *const std.process.Environ.Map, a: std.mem.Allocator) !?[:0]const u8 {
    return switch (builtin.os.tag) {
        .windows => folder(env, a, "APPDATA", "", "", "lookout-marine"),
        .macos, .ios => folder(env, a, "", "HOME", "Library/Application Support", "LookoutMarine"),
        else => folder(env, a, "XDG_CONFIG_HOME", "HOME", ".config", "lookout-marine"),
    };
}

/// The folder of the charts that the app prepares.
fn charts(env: *const std.process.Environ.Map, a: std.mem.Allocator) !?[:0]const u8 {
    return switch (builtin.os.tag) {
        .windows => folder(env, a, "LOCALAPPDATA", "", "", "lookout-marine/Charts"),
        .macos, .ios => folder(env, a, "", "HOME", "Library/Application Support", "Lookout/Charts"),
        else => folder(env, a, "XDG_DATA_HOME", "HOME", ".local/share", "lookout-marine/charts"),
    };
}

/// The folder of the files from NOAA.
fn downloads(env: *const std.process.Environ.Map, a: std.mem.Allocator) !?[:0]const u8 {
    return switch (builtin.os.tag) {
        .windows => folder(env, a, "LOCALAPPDATA", "", "", "lookout-marine/Downloads"),
        .macos, .ios => folder(env, a, "", "HOME", "Documents", "Charts/NOAA"),
        else => folder(env, a, "XDG_DATA_HOME", "HOME", ".local/share", "lookout-marine/downloads/NOAA"),
    };
}

/// `NAME/last`, or `HOME_NAME/below/last` when `NAME` is not set.
fn folder(env: *const std.process.Environ.Map, a: std.mem.Allocator, name: []const u8, home: []const u8, below: []const u8, last: []const u8) !?[:0]const u8 {
    if (name.len > 0) if (env.get(name)) |x| if (std.fs.path.isAbsolute(x)) return try std.fs.path.joinZ(a, &.{ x, last });
    if (home.len == 0) return null;
    return try std.fs.path.joinZ(a, &.{ env.get(home) orelse return null, below, last });
}

/// The text of `puts`.
fn write(_: ?*anyopaque, bytes: []const u8) void {
    std.debug.print("{s}", .{bytes});
}

/// `exit`: the chart closes first, so the core writes its settings.
fn exit(code: u8) noreturn {
    end();
    std.process.exit(code);
}

fn end() void {
    close();
    ch.stop();
    if (ch.store) |s| c.lookout_store_close(s);
    ch.store = null;
}

fn wake(_: ?*anyopaque) void {
    ui.app.post();
}

fn drain(app: *ztk.App) bool {
    view.refresh();
    const ran = answers.drain(app.it);
    return (if (next_drain) |f| f(app) else false) or ran;
}

fn send(_: ?*anyopaque, name: [:0]const u8) void {
    if (ui.app.root) |w| ui.app.virtualEvent(w, name);
}

fn run(_: ?*anyopaque, script: []const u8) void {
    ui.app.callback(script);
}

// Zig 0.16's std.json in the core calls roundq, which the compiler_rt of
// Zig 0.17 has no more. Only Windows links the core without its own.
comptime {
    if (builtin.os.tag == .windows) @export(&roundq, .{ .name = "roundq" });
}
fn roundq(x: f128) callconv(.c) f128 {
    return @round(x);
}
