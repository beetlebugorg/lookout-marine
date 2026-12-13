//! The program of the ztk shell. It makes a ztcl interpreter, a ztk
//! backend, and a ztk App, registers the commands of the namespace
//! `lookout::` (the bridge to the C API of the core), and runs
//! `ztk/app/main.tcl`.
//!
//! Stage 1 of docs/dev/ztk-port.md: the core opens with no window, and
//! `lookout::frame PHOTO` renders one frame offscreen, reads it back with
//! `lookout_snapshot_rgba`, and puts it into a Tk photo as a binary PPM.
//! The chrome calls `lookout::frame` only when `lookout::dirty` is true,
//! so an idle chart costs no CPU time.
//!
//! Units on this boundary are SI and degrees, as on each boundary of the
//! core. Window coordinates are logical pixels.
// SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const ztk = @import("ztk");
const c = @import("c_lookout");

const Value = ztcl.Value;
const Interp = ztcl.Interp;
const Cmd = ztcl.interp.Cmd;

/// The one chart of the window. Null until `lookout::open`.
var chart: ?*c.lookout = null;
var width: u32 = 0;
var height: u32 = 0;
/// The RGBA frame and the PPM of it. Both have the size of the chart.
var rgba: []u8 = &.{};
var ppm: []u8 = &.{};
var gpa: std.mem.Allocator = undefined;
var io: std.Io = undefined;
/// The file of the frame of stage 1, in the runtime folder of the user.
var frame_path: []const u8 = "";

const main_tcl = @embedFile("main_tcl");

pub fn main(init: std.process.Init) !void {
    gpa = init.gpa;
    io = init.io;
    const run_dir = init.environ_map.get("XDG_RUNTIME_DIR") orelse "/tmp";
    frame_path = try std.fmt.allocPrint(gpa, "{s}/lookout-ztk-{d}.ppm", .{ run_dir, std.c.getpid() });
    defer gpa.free(frame_path);
    defer std.Io.Dir.cwd().deleteFile(io, frame_path) catch {};
    var it: Interp = undefined;
    try it.init(gpa);
    defer it.deinit();
    // The capabilities that the ztk program turns on by default: the file
    // commands on the real paths of the host, the channels, and the clock.
    const Cap = ztcl.interp.Capability;
    try it.allow(@backingInt(Cap.file) | @backingInt(Cap.channels) | @backingInt(Cap.clock));
    try ztcl.fsroot.setHost(&it);

    const headless = if (init.environ_map.get("ZTK_HEADLESS")) |v| std.mem.eql(u8, v, "1") else false;
    var head: ?*ztk.headless.Headless = null;
    var wl: if (ztk.wayland_enabled) ?*ztk.wayland.Wayland else void = if (ztk.wayland_enabled) null else {};
    const platform = blk: {
        if (headless or !ztk.wayland_enabled) {
            head = try ztk.headless.Headless.init(gpa);
            break :blk head.?.platform();
        }
        if (ztk.wayland_enabled) {
            wl = try ztk.wayland.Wayland.init(gpa, .{
                .runtime_dir = init.environ_map.get("XDG_RUNTIME_DIR"),
                .display = init.environ_map.get("WAYLAND_DISPLAY"),
                .app_id = "org.beetlebug.lookout",
            });
            break :blk wl.?.platform();
        }
        unreachable;
    };
    defer if (head) |h| h.deinit();
    defer if (ztk.wayland_enabled) if (wl) |w| w.deinit();

    const app = try ztk.App.init(gpa, &it, .{ .platform = platform, .on_exit = onExit });
    defer app.deinit();
    defer close();

    try register(&it);
    // The arguments of the program are the chart files, in `::argv`.
    var args = try init.minimal.args.iterateAllocator(gpa);
    defer args.deinit();
    _ = args.skip();
    var words: std.ArrayList(Value) = .empty;
    defer words.deinit(gpa);
    while (args.next()) |a| try words.append(gpa, .{ .str = try it.alloc().dupe(u8, a) });
    try it.setVar("::argv", try ztcl.value.newList(it.alloc(), words.items));
    // ztcl leaves `::env` empty; the script reads LOOKOUT_SNAPSHOT from it.
    var env_it = init.environ_map.iterator();
    while (env_it.next()) |e| {
        const name = try std.fmt.allocPrint(it.alloc(), "::env({s})", .{e.key_ptr.*});
        try it.setVar(name, .{ .str = try it.alloc().dupe(u8, e.value_ptr.*) });
    }
    if (init.environ_map.get("LOOKOUT_FRAMES")) |n| app.max_frames = std.fmt.parseInt(u32, n, 10) catch 0;

    app.runScript(main_tcl) catch {
        std.debug.print("lookout-ztk: {s}\n", .{it.str(it.result) catch "error"});
        return error.ScriptFailed;
    };
    try app.run();
}

fn onExit(code: u8) noreturn {
    std.process.exit(code);
}

fn register(it: *Interp) !void {
    const cmds = .{
        .{ "::lookout::open", cmdOpen },
        .{ "::lookout::close", cmdClose },
        .{ "::lookout::resize", cmdResize },
        .{ "::lookout::view", cmdView },
        .{ "::lookout::fit", cmdFit },
        .{ "::lookout::pan", cmdPan },
        .{ "::lookout::zoom", cmdZoom },
        .{ "::lookout::geo", cmdGeo },
        .{ "::lookout::scale", cmdScale },
        .{ "::lookout::scheme", cmdScheme },
        .{ "::lookout::toggle", cmdToggle },
        .{ "::lookout::dirty", cmdDirty },
        .{ "::lookout::frame", cmdFrame },
        .{ "::lookout::bake", cmdBake },
    };
    inline for (cmds) |e| try it.register(e[0], e[1]);
}

fn need(it: *Interp) ztcl.Error!*c.lookout {
    return chart orelse it.fail("no chart is open: use lookout::open", .{});
}

fn close() void {
    if (chart) |h| c.lookout_close(h);
    chart = null;
    gpa.free(rgba);
    gpa.free(ppm);
    rgba = &.{};
    ppm = &.{};
}

/// Sizes the frame buffers for a chart of `w` by `h` pixels.
fn sizeBuffers(w: u32, h: u32) !void {
    const n = @as(usize, w) * h;
    const header = try std.fmt.allocPrint(gpa, "P6\n{d} {d}\n255\n", .{ w, h });
    defer gpa.free(header);
    gpa.free(rgba);
    gpa.free(ppm);
    rgba = &.{};
    ppm = &.{};
    rgba = try gpa.alloc(u8, n * 4);
    ppm = try gpa.alloc(u8, header.len + n * 3);
    @memcpy(ppm[0..header.len], header);
    width = w;
    height = h;
}

/// `lookout::open WIDTH HEIGHT PATH ?PATH ...?`: opens baked charts with
/// no window.
fn cmdOpen(it: *Interp, argv: []const Value, _: ?*Cmd) ztcl.Error!Value {
    if (argv.len < 4) return it.wrongArgs("lookout::open width height path ?path ...?");
    const w: u32 = @intCast(@max(1, try it.int(argv[1])));
    const h: u32 = @intCast(@max(1, try it.int(argv[2])));
    const a = it.alloc();
    const paths = try a.alloc([*:0]const u8, argv.len - 3);
    for (argv[3..], paths) |v, *p| p.* = try a.dupeSentinel(u8, try it.str(v), 0);
    close();
    chart = c.lookout_open_charts(@ptrCast(paths.ptr), paths.len, w, h, 0, 0) orelse
        return it.fail("cannot open the charts", .{});
    sizeBuffers(w, h) catch return it.fail("out of memory", .{});
    var v: c.lookout_view = undefined;
    c.lookout_default_view(chart.?, &v);
    c.lookout_set_view(chart.?, &v);
    return Value.empty;
}

fn cmdClose(_: *Interp, _: []const Value, _: ?*Cmd) ztcl.Error!Value {
    close();
    return Value.empty;
}

/// `lookout::resize WIDTH HEIGHT`, in logical pixels.
fn cmdResize(it: *Interp, argv: []const Value, _: ?*Cmd) ztcl.Error!Value {
    if (argv.len != 3) return it.wrongArgs("lookout::resize width height");
    const h = try need(it);
    const nw: u32 = @intCast(@max(1, try it.int(argv[1])));
    const nh: u32 = @intCast(@max(1, try it.int(argv[2])));
    if (nw == width and nh == height) return Value.empty;
    if (c.lookout_resize(h, nw, nh) != 0) return it.fail("cannot resize the chart", .{});
    sizeBuffers(nw, nh) catch return it.fail("out of memory", .{});
    return Value.empty;
}

/// `lookout::view ?LON LAT ZOOM ROTATION?`: gives or sets the camera.
fn cmdView(it: *Interp, argv: []const Value, _: ?*Cmd) ztcl.Error!Value {
    const h = try need(it);
    var v: c.lookout_view = undefined;
    if (argv.len == 5) {
        v = .{ .lon = try it.real(argv[1]), .lat = try it.real(argv[2]), .zoom = try it.real(argv[3]), .rotation_deg = try it.real(argv[4]) };
        c.lookout_set_view(h, &v);
        return Value.empty;
    }
    if (argv.len != 1) return it.wrongArgs("lookout::view ?lon lat zoom rotation?");
    c.lookout_get_view(h, &v);
    return ztcl.value.newList(it.alloc(), &.{ .{ .double = v.lon }, .{ .double = v.lat }, .{ .double = v.zoom }, .{ .double = v.rotation_deg } });
}

fn cmdFit(it: *Interp, _: []const Value, _: ?*Cmd) ztcl.Error!Value {
    const h = try need(it);
    var v: c.lookout_view = undefined;
    c.lookout_fit_chart(h, &v);
    c.lookout_set_view(h, &v);
    return Value.empty;
}

/// `lookout::pan DX DY`, in logical pixels.
fn cmdPan(it: *Interp, argv: []const Value, _: ?*Cmd) ztcl.Error!Value {
    if (argv.len != 3) return it.wrongArgs("lookout::pan dx dy");
    c.lookout_pan_logical(try need(it), @floatCast(try it.real(argv[1])), @floatCast(try it.real(argv[2])));
    return Value.empty;
}

/// `lookout::zoom DZOOM X Y`: zooms by DZOOM levels about the point X Y.
fn cmdZoom(it: *Interp, argv: []const Value, _: ?*Cmd) ztcl.Error!Value {
    if (argv.len != 4) return it.wrongArgs("lookout::zoom dzoom x y");
    c.lookout_zoom_at_logical(try need(it), try it.real(argv[1]), @floatCast(try it.real(argv[2])), @floatCast(try it.real(argv[3])));
    return Value.empty;
}

/// `lookout::geo X Y`: the longitude and the latitude at a point of the
/// window, in degrees.
fn cmdGeo(it: *Interp, argv: []const Value, _: ?*Cmd) ztcl.Error!Value {
    if (argv.len != 3) return it.wrongArgs("lookout::geo x y");
    const h = try need(it);
    const d = c.lookout_pixel_density(h);
    var lon: f64 = 0;
    var lat: f64 = 0;
    c.lookout_screen_to_geo(h, @as(f32, @floatCast(try it.real(argv[1]))) * d, @as(f32, @floatCast(try it.real(argv[2]))) * d, &lon, &lat);
    return ztcl.value.newList(it.alloc(), &.{ .{ .double = lon }, .{ .double = lat } });
}

/// `lookout::scale`: the denominator of the scale of the view.
fn cmdScale(it: *Interp, _: []const Value, _: ?*Cmd) ztcl.Error!Value {
    return .{ .double = c.lookout_scale_denominator(try need(it)) };
}

fn cmdScheme(it: *Interp, _: []const Value, _: ?*Cmd) ztcl.Error!Value {
    c.lookout_cycle_scheme(try need(it));
    return Value.empty;
}

/// `lookout::toggle text|soundings|other`.
fn cmdToggle(it: *Interp, argv: []const Value, _: ?*Cmd) ztcl.Error!Value {
    if (argv.len != 2) return it.wrongArgs("lookout::toggle text|soundings|other");
    const h = try need(it);
    const what = try it.str(argv[1]);
    if (std.mem.eql(u8, what, "text")) {
        c.lookout_toggle_text(h);
    } else if (std.mem.eql(u8, what, "soundings")) {
        c.lookout_toggle_soundings(h);
    } else if (std.mem.eql(u8, what, "other")) {
        c.lookout_toggle_other_category(h);
    } else return it.fail("bad layer \"{s}\": must be text, soundings, or other", .{what});
    return Value.empty;
}

/// `lookout::dirty`: 1 when the chart has a new frame to draw.
fn cmdDirty(it: *Interp, _: []const Value, _: ?*Cmd) ztcl.Error!Value {
    const h = try need(it);
    return .{ .int = @intFromBool(c.lookout_needs_redraw(h) != 0 or c.lookout_animating(h) != 0) };
}

/// `lookout::frame PHOTO`: renders a frame offscreen and puts it into the
/// photo PHOTO.
fn cmdFrame(it: *Interp, argv: []const Value, _: ?*Cmd) ztcl.Error!Value {
    if (argv.len != 2) return it.wrongArgs("lookout::frame photo");
    const h = try need(it);
    if (c.lookout_render(h) < 0) return it.fail("the frame did not render", .{});
    if (c.lookout_snapshot_rgba(h, rgba.ptr, rgba.len) != 0) return it.fail("cannot read the frame", .{});
    const px = ppm[ppm.len - rgba.len / 4 * 3 ..];
    for (0..rgba.len / 4) |i| @memcpy(px[i * 3 ..][0..3], rgba[i * 4 ..][0..3]);
    // `photo put` with a byte array converts it to text and parses it as a
    // list first (ztk request R2), so the frame goes through a file.
    std.Io.Dir.cwd().writeFile(io, .{ .sub_path = frame_path, .data = ppm }) catch
        return it.fail("cannot write the frame to {s}", .{frame_path});
    return it.callWords(&.{ argv[1], .{ .str = "read" }, .{ .str = frame_path }, .{ .str = "-format" }, .{ .str = "ppm" } });
}

/// `lookout::bake OUT CELL`: bakes the S-57 cell CELL into the chart file
/// OUT and waits for the end. For the gate and the tests.
fn cmdBake(it: *Interp, argv: []const Value, _: ?*Cmd) ztcl.Error!Value {
    if (argv.len != 3) return it.wrongArgs("lookout::bake out cell");
    const a = it.alloc();
    const out = try a.dupeSentinel(u8, try it.str(argv[1]), 0);
    const cell = try a.dupeSentinel(u8, try it.str(argv[2]), 0);
    const src = try a.dupeSentinel(u8, std.fs.path.dirname(cell) orelse ".", 0);
    const ins = [_][*:0]const u8{cell.ptr};
    const outs = [_][*:0]const u8{out.ptr};
    const b = c.lookout_bake_start(src.ptr, @ptrCast(&ins), @ptrCast(&outs), 1, 0, 0, 0) orelse
        return it.fail("the bake did not start", .{});
    defer c.lookout_bake_free(b);
    var p: c.lookout_bake_progress = undefined;
    while (true) {
        c.lookout_bake_poll(b, &p);
        if (p.running == 0) break;
        std.Io.sleep(io, .fromMilliseconds(20), .awake) catch {};
    }
    if (p.ok == 0 or p.baked == 0) return it.fail("the bake failed: {s}", .{std.mem.sliceTo(&p.why, 0)});
    return Value.empty;
}
