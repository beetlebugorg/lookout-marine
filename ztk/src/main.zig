//! The new app: the start and the end of its parts, in the right order.
//!
//!     lookout ?SCRIPT.tcl?
//!
//! The script has `lookout::` and the widgets of ztk. `ZTK_HEADLESS=1` runs it
//! with no display.

const std = @import("std");
const ztk = @import("ztk");
const c = @import("c.zig");
const answer = @import("answer.zig");
const chart = @import("chart.zig");
const command = @import("command.zig");
const surface = @import("surface.zig");

var ui: ztk.Ui = undefined;
var answers: answer.Answers = undefined;
var ch: chart.Chart = undefined;
/// The drain that ztk had before.
var next_drain: ?*const fn (*ztk.App) bool = null;

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 2) {
        std.debug.print("usage: lookout SCRIPT.tcl\n", .{});
        std.process.exit(2);
    }
    const script = try std.Io.Dir.cwd().readFileAlloc(init.io, args[1], init.arena.allocator(), .limited(16 << 20));

    try ui.init(gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    ui.it.output = .{ .ctx = null, .write = write, .err = write };
    ui.app.on_exit = exit;
    answers = .{ .gpa = gpa, .io = init.io, .wake = wake, .send = send, .run = run };
    defer answers.deinit();
    next_drain = ui.app.inbox_drain;
    ui.app.inbox_drain = drain;
    // The chart thread can send at any time, so a wait never ends as one
    // that no event can end.
    ui.app.inbox_sources += 1;

    var offscreen: surface.Offscreen = .{ .gpa = gpa };
    defer offscreen.deinit();
    ch = .{
        .gpa = gpa,
        .io = init.io,
        .api = &c.core,
        .surface = offscreen.surface(),
        .answers = &answers,
        .shared = .{ .io = init.io },
    };
    command.app = .{ .chart = &ch, .answers = &answers };
    try ui.app.it.register("lookout::chart", @import("areas/chart.zig").run);
    try ui.app.it.register("lookout::format", @import("areas/format.zig").run);
    try ch.start();
    defer ch.stop();

    ui.app.runScript(script) catch {
        std.debug.print("{s}\n", .{ui.lastError()});
        exit(1);
    };
    try ui.run();
}

/// The text of `puts`.
fn write(_: ?*anyopaque, bytes: []const u8) void {
    std.debug.print("{s}", .{bytes});
}

/// `exit`: the chart closes first, so the core writes its settings.
fn exit(code: u8) noreturn {
    ch.stop();
    std.process.exit(code);
}

fn wake(_: ?*anyopaque) void {
    ui.app.post();
}

fn drain(app: *ztk.App) bool {
    const ran = answers.drain(app.it);
    return (if (next_drain) |f| f(app) else false) or ran;
}

fn send(_: ?*anyopaque, name: [:0]const u8) void {
    if (ui.app.root) |w| ui.app.virtualEvent(w, name);
}

fn run(_: ?*anyopaque, script: []const u8) void {
    ui.app.callback(script);
}
