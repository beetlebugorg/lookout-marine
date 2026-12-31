//! `lookout::chart`: the view and the camera, with ztk/README.md as the
//! contract.
//!
//! It is the example for the other areas. Each verb is one of three kinds:
//!
//! - **State** reads `ch.read()`, the copy of the last frame.
//! - **Action** gives a job to the chart thread with `ch.act`.
//! - **Question** does the same with `ch.ask`, and the job gives a value back.
//!   One that takes long goes with `ch.askAside`, so that no frame waits.
//!
//! The verbs are above, and run on the main thread. The jobs are below, and run
//! on the chart thread. A job never uses the interpreter.

const std = @import("std");
const ztcl = @import("ztcl");
const chart = @import("../chart.zig");
const core = @import("../c.zig");
const command = @import("../command.zig");
const state = @import("../state.zig");
const Call = command.Call;
const Chart = chart.Chart;
const Before = chart.Before;
const Value = ztcl.Value;
const Result = ztcl.Error!Value;

pub const run = command.area("chart", .{
    .view = view,
    .scale = scale,
    .overscale = overscale,
    .finer = finer,
    .building = building,
    .withdrawn = withdrawn,
    .remembered = remembered,
    .follow = follow,
    .foot = foot,
    .courseup = courseup,
    .pan = pan,
    .fling = fling,
    .zoom = zoom,
    .rotate = rotate,
    .northup = northup,
    .go = go,
    .fit = fit,
    .glide = glide,
    .motion = motion,
    .trip = trip,
    .place = place,
    .water = water,
    .outdated = outdated,
    .refused = refused,
    .waiting = waiting,
    .sooner = sooner,
    .loading = loading,
    .lacking = lacking,
    .faults = faults,
    .pin = pin,
    .unpin = unpin,
    .pins = pins,
    .draw = draw,
    .open = open,
    .close = close,
    .state = status,
    .memory = memory,
});

fn ch() *Chart {
    return command.app.chart;
}

// ---- State -------------------------------------------------------------------

fn view(c: Call) Result {
    try c.count(0, 0, "");
    const v = ch().read().view;
    return c.list(.{ v.lon, v.lat, v.zoom, v.rotation_deg });
}

fn scale(c: Call) Result {
    try c.count(0, 0, "");
    return .{ .double = ch().read().scale };
}

fn overscale(c: Call) Result {
    try c.count(0, 0, "");
    return .{ .double = ch().read().overscale };
}

/// The zoom from which on a more detailed chart of this view shows, or 0 when none waits
fn finer(c: Call) Result {
    try c.count(0, 0, "");
    return .{ .double = ch().read().finer };
}

fn building(c: Call) Result {
    try c.count(0, 0, "");
    return .{ .int = @intFromBool(ch().read().building) };
}

fn withdrawn(c: Call) Result {
    try c.count(0, 0, "");
    return .{ .int = @intFromBool(ch().read().withdrawn) };
}

fn remembered(c: Call) Result {
    try c.count(0, 0, "");
    return .{ .int = @intFromBool(ch().remembers) };
}

fn status(c: Call) Result {
    try c.count(0, 0, "");
    const s = ch().read();
    // The chart before says `open` until the thread takes the new order.
    const opening = s.opens != ch().asked or s.status == .opening;
    const name: Value = .{ .str = if (opening) "opening" else @tagName(s.status) };
    // The first start on a device makes the symbols, which takes a moment.
    if (opening and ch().api.atlas_cache_ready() == 0) return c.list(.{ name, "symbols" });
    if (opening) return name;
    if (s.status != .failed) return name;
    return c.list(.{ name, try c.it.alloc().dupe(u8, s.reasonText()) });
}

fn follow(c: Call) Result {
    try c.count(0, 1, "?on?");
    if (c.args.len == 0) return .{ .str = @tagName(ch().read().follow) };
    try ch().leave(followJob, try c.boolean(0));
    return .empty;
}

/// How much of the foot of the chart the app covers, in points. The boat that the chart
/// follows stands above it.
fn foot(c: Call) Result {
    try c.count(1, 1, "points");
    const points = try c.number(0);
    if (!(points >= 0)) return c.fail("NUMBER", "expected a number of points from 0 up but got \"{d}\"", .{points});
    try ch().act(footJob, @as(f32, @floatCast(points)));
    return .empty;
}

fn courseup(c: Call) Result {
    try c.count(0, 1, "?on?");
    if (c.args.len == 0) return .{ .str = @tagName(ch().read().courseup) };
    try ch().act(courseupJob, try c.boolean(0));
    return .empty;
}

/// A hand has the chart: a long way ends at its place.
fn arrive() void {
    if (ch().surface.arrive) |f| f();
}

// ---- Actions -----------------------------------------------------------------

fn pan(c: Call) Result {
    try c.count(2, 2, "dx dy");
    const dx = try c.number(0);
    arrive();
    try ch().pan(dx, try c.number(1));
    return .empty;
}

fn fling(c: Call) Result {
    try c.count(2, 2, "vx vy");
    const vx = try c.number(0);
    arrive();
    try ch().act(flingJob, [2]f64{ vx, try c.number(1) });
    return .empty;
}

const Zoom = struct { steps: f64, at: ?[2]f64, ease: bool, symbol: bool };

fn zoom(c: Call) Result {
    try c.count(1, null, "steps ?-at {x y}? ?-ease bool? ?-symbol bool?");
    const steps = try c.number(0);
    const o = try c.options(1, struct { at: ?[2]f64 = null, ease: bool = true, symbol: bool = false });
    arrive();
    try ch().act(zoomJob, Zoom{ .steps = steps, .at = o.at, .ease = o.ease, .symbol = o.symbol });
    return .empty;
}

fn rotate(c: Call) Result {
    try c.count(4, 4, "x0 y0 x1 y1");
    var p: [4]f64 = undefined;
    for (&p, 0..) |*x, i| x.* = try c.number(i);
    arrive();
    try ch().act(rotateJob, p);
    return .empty;
}

fn northup(c: Call) Result {
    try c.count(0, 0, "");
    try ch().act(northupJob, {});
    return .empty;
}

const Go = struct { at: [2]f64, zoom: ?f64, scale: ?f64, rotation: ?f64, ease: bool };

fn go(c: Call) Result {
    try c.count(2, null, "lon lat ?-zoom z? ?-scale n? ?-rotation degrees? ?-ease bool?");
    const at = try c.place(0);
    const o = try c.options(2, struct { zoom: ?f64 = null, scale: ?f64 = null, rotation: ?f64 = null, ease: bool = true });
    if (o.zoom != null and o.scale != null) return c.fail("OPTION", "-zoom and -scale do not go together", .{});
    if (o.scale) |n| if (n <= 0) return c.fail("NUMBER", "expected a scale above 0 but got \"{d}\"", .{n});
    try ch().leave(goJob, Go{ .at = at, .zoom = o.zoom, .scale = o.scale, .rotation = o.rotation, .ease = o.ease });
    return .empty;
}

/// All open charts, or with `detail` the one with the most detail
const Fit = struct { detail: bool = false, ease: bool = true };

fn fit(c: Call) Result {
    try c.count(0, null, "?-detail bool? ?-ease bool?");
    try ch().leave(fitJob, try c.options(0, Fit));
    return .empty;
}

/// How long the chart glides to a new view, in seconds. With 0 each move is
/// there at once, a zoom too.
fn glide(c: Call) Result {
    try c.count(1, 1, "seconds");
    try ch().act(glideJob, try c.number(0));
    return .empty;
}

/// The two pictures of a long way as the widget drew them last, for a test: a
/// dict with `kind`, and with `old` and `new`, each `{scale turn x y opacity}`.
/// Empty when the chart is at its place.
fn motion(c: Call) Result {
    try c.count(0, 0, "");
    const m = (if (ch().surface.motion) |f| f() else null) orelse return .empty;
    const o = m.old();
    const n = m.new();
    return c.list(.{
        "kind", @tagName(m.kind),
        "old",  try c.list(.{ o.map.scale, o.map.turn, o.map.x, o.map.y, o.opacity }),
        "new",  try c.list(.{ n.map.scale, n.map.turn, n.map.x, n.map.y, n.opacity }),
    });
}

/// The number of the long way whose view is on the screen, or `away`
fn trip(c: Call) Result {
    try c.count(0, 0, "");
    // The number is read after the count: the thread counts the way before it ends the order.
    const leaves = ch().leaving.load(.acquire) > 0;
    const n = if (ch().surface.trip) |f| f() else 0;
    return if (leaves or n == null) .{ .str = "away" } else .{ .int = n.? };
}

fn open(c: Call) Result {
    try c.count(1, 3, "paths ?-behind paths?");
    const a = c.it.alloc();
    const o = try c.options(1, struct { behind: []const u8 = "" });
    const near = try c.it.list(c.args[0]);
    const far = try c.it.list(.{ .str = o.behind });
    const paths = try a.alloc([:0]const u8, near.len + far.len);
    for (near, paths[0..near.len]) |w, *p| p.* = try a.dupeSentinel(u8, try c.it.str(w), 0);
    for (far, paths[near.len..]) |w, *p| p.* = try a.dupeSentinel(u8, try c.it.str(w), 0);
    try ch().act(openJob, .{ @as([]const [:0]const u8, paths), near.len });
    ch().asked += 1;
    return .empty;
}

fn close(c: Call) Result {
    try c.count(0, 0, "");
    try ch().act(closeJob, {});
    return .empty;
}

fn memory(c: Call) Result {
    try c.count(1, 1, "low");
    if (!std.mem.eql(u8, try c.text(0), "low")) return c.fail("ARGS", "bad memory state \"{s}\": must be low", .{try c.text(0)});
    try ch().act(memoryJob, {});
    return .empty;
}

// ---- Questions ---------------------------------------------------------------

fn place(c: Call) Result {
    try c.count(4, 4, "x y -command cmd");
    const x = try c.number(0);
    const y = try c.number(1);
    const o = try c.options(2, struct { command: []const u8 = "" });
    try ch().ask(o.command, placeJob, [2]f64{ x, y });
    return .empty;
}

fn water(c: Call) Result {
    try c.count(5, 5, "x y distance -command cmd");
    const p: [3]f64 = .{ try c.number(0), try c.number(1), try c.number(2) };
    if (p[2] < 0 or p[2] > max_water) return c.fail("NUMBER", "expected a distance from 0 to {d} but got \"{d}\"", .{ max_water, p[2] });
    const o = try c.options(3, struct { command: []const u8 = "" });
    try ch().askAside(o.command, waterSpot, p, waterJob);
    return .empty;
}

/// How many files of the `-behind` of `open` are not in the picture yet
fn waiting(c: Call) Result {
    try c.count(0, 0, "");
    return .{ .int = ch().read().waiting };
}

/// Those of the paths that still open behind the picture come before the others.
fn sooner(c: Call) Result {
    try c.count(1, 1, "paths");
    const a = c.it.alloc();
    const words = try c.it.list(c.args[0]);
    const paths = try a.alloc([:0]const u8, words.len);
    for (words, paths) |w, *p| p.* = try a.dupeSentinel(u8, try c.it.str(w), 0);
    try ch().act(soonerJob, .{@as([]const [:0]const u8, paths)});
    return .empty;
}

/// 1 until the charts of each `sooner` before are in the picture
fn loading(c: Call) Result {
    try c.count(2, 2, "-command cmd");
    const o = try c.options(0, struct { command: []const u8 = "" });
    try ch().ask(o.command, loadingJob, {});
    return .empty;
}

/// `refused` gives how many files did not open or failed since. With a command it
/// gives a list of PATH REASON for them.
fn refused(c: Call) Result {
    if (c.args.len == 0) return .{ .int = ch().read().refused };
    try c.count(2, 2, "?-command cmd?");
    const o = try c.options(0, struct { command: []const u8 = "" });
    try ch().ask(o.command, refusedJob, {});
    return .empty;
}

/// The files of the open charts that draw from their own file and lack an update
fn lacking(c: Call) Result {
    try c.count(2, 2, "-command cmd");
    const o = try c.options(0, struct { command: []const u8 = "" });
    try ch().ask(o.command, lackingJob, {});
    return .empty;
}

/// A number that is another one when `refused` or `lacking` have other files
fn faults(c: Call) Result {
    try c.count(0, 0, "");
    return .{ .int = ch().read().faults };
}

fn outdated(c: Call) Result {
    try c.count(2, 2, "-command cmd");
    const o = try c.options(0, struct { command: []const u8 = "" });
    try ch().ask(o.command, outdatedJob, {});
    return .empty;
}

// ---- Pins --------------------------------------------------------------------

/// The names of the pins. The chart thread knows only the ids, and each `pin`
/// takes a new id, so a pin never shows at the place of an old one with the
/// same name. Only the main thread.
var names: [state.max_pins]Name = @splat(.{});
var last_id: u32 = 0;

const Name = struct {
    /// 0 for a free row.
    id: u32 = 0,
    buf: [64]u8 = undefined,
    len: usize = 0,

    fn text(n: *const Name) []const u8 {
        return n.buf[0..n.len];
    }
};

fn find(name: []const u8) ?*Name {
    for (&names) |*n| if (n.id != 0 and std.mem.eql(u8, n.text(), name)) return n;
    return null;
}

fn pin(c: Call) Result {
    try c.count(3, 3, "name lon lat");
    const name = try c.text(0);
    const at = try c.place(1);
    if (name.len > @as(Name, undefined).buf.len) return c.fail("ARGS", "the name of a pin has more than 64 bytes", .{});
    const n = find(name) orelse for (&names) |*n| {
        if (n.id == 0) break n;
    } else return c.fail("FULL", "there are {d} pins already", .{state.max_pins});
    // The old place goes and the new one comes in one job, so no frame is
    // without the pin.
    const id = last_id +% 1;
    try ch().act(pinJob, Pin{ .old = n.id, .new = .{ .id = id, .lon = at[0], .lat = at[1] } });
    last_id = id;
    n.id = id;
    n.len = name.len;
    @memcpy(n.buf[0..name.len], name);
    return .empty;
}

fn unpin(c: Call) Result {
    try c.count(1, 1, "name");
    // A screen that closes may do it twice.
    const n = find(try c.text(0)) orelse return .empty;
    try ch().act(unpinJob, n.id);
    n.id = 0;
    return .empty;
}

fn pins(c: Call) Result {
    try c.count(0, 0, "");
    const s = ch().read();
    const a = c.it.alloc();
    var out: std.ArrayList(Value) = .empty;
    if (s.ready) for (s.pins[0..s.pin_count]) |p| for (&names) |*n| if (n.id == p.id) {
        try out.append(a, .{ .str = try a.dupe(u8, n.text()) });
        try out.append(a, try c.list(.{ p.x, p.y }));
    };
    return ztcl.value.newList(a, out.items);
}

const Drawing = struct { source: [:0]const u8, json: []const u8 };

/// The drawings of one plugin: a batch as in `lookout_overlay_draw`, or with no
/// batch the end of all of them.
fn draw(c: Call) Result {
    try c.count(1, 2, "source ?batch?");
    const a = c.it.alloc();
    const source = try a.dupeSentinel(u8, try c.text(0), 0);
    if (c.args.len == 1) try ch().act(eraseJob, source) else try ch().act(drawJob, Drawing{ .source = source, .json = try c.text(1) });
    return .empty;
}

// ---- Jobs, on the chart thread -------------------------------------------------

fn drawJob(x: *Chart, d: Drawing) void {
    if (x.h) |h| _ = x.api.overlay_draw(h, d.source, d.json.ptr, d.json.len);
}

fn eraseJob(x: *Chart, source: [:0]const u8) void {
    if (x.h) |h| x.api.overlay_clear(h, source);
}

fn glideJob(x: *Chart, seconds: f64) void {
    x.glide = seconds;
}

fn followJob(x: *Chart, on: bool) void {
    const h = x.h orelse return;
    const old = Before.at(x, h);
    x.api.follow_set(h, @intFromBool(on));
    if (on) old.glideOn();
}

fn footJob(x: *Chart, points: f32) void {
    x.foot = points;
    const h = x.h orelse return;
    // With nothing that follows, a move on its way goes on.
    if (x.api.follow_active(h) == 0) return x.api.follow_foot(h, points);
    const old = Before.at(x, h);
    x.api.follow_foot(h, points);
    old.glideOn();
}

fn courseupJob(x: *Chart, on: bool) void {
    const h = x.h orelse return;
    const old = Before.at(x, h);
    x.api.course_up_set(h, @intFromBool(on));
    if (on) old.glideOn();
}

fn flingJob(x: *Chart, v: [2]f64) void {
    if (x.h) |h| x.api.fling_start(h, v[0], v[1]);
}

fn zoomJob(x: *Chart, z: Zoom) void {
    const h = x.h orelse return;
    const at = z.at orelse [2]f64{ @as(f64, @floatFromInt(x.size.w)) / 2, @as(f64, @floatFromInt(x.size.h)) / 2 };
    const eases = z.ease and (x.glide orelse 1) > 0;
    if (z.symbol) return x.api.zoom_on_symbol(h, z.steps, @floatCast(at[0]), @floatCast(at[1]), @intFromBool(eases));
    const f = if (eases) x.api.zoom_at_logical else x.api.zoom_about_logical;
    f(h, z.steps, @floatCast(at[0]), @floatCast(at[1]));
}

fn rotateJob(x: *Chart, p: [4]f64) void {
    if (x.h) |h| x.api.rotate_drag_logical(h, @floatCast(p[0]), @floatCast(p[1]), @floatCast(p[2]), @floatCast(p[3]));
}

fn northupJob(x: *Chart, _: void) void {
    const h = x.h orelse return;
    const old = Before.at(x, h);
    x.api.reset_rotation(h);
    old.glideOn();
}

fn goJob(x: *Chart, g: Go) void {
    const h = x.h orelse return;
    const api = x.api;
    const old = Before.at(x, h);
    defer if (g.ease) old.glideOn();
    // With follow on, the next frame would take the chart back to the boat.
    api.follow_set(h, 0);
    var v: core.View = .{};
    api.get_view(h, &v);
    v.lon = g.at[0];
    v.lat = g.at[1];
    if (g.zoom) |z| v.zoom = z;
    if (g.rotation) |d| v.rotation_deg = d;
    // Far out, the edge of the world holds the chart away from a place in the north.
    if (g.scale != null) v.zoom = @max(v.zoom, 10);
    api.set_view(h, &v);
    const n = g.scale orelse return;
    // The scale of a zoom depends on the latitude, so it is read at the new
    // place, and with it the rotation, which can be the end of a turn.
    api.get_view(h, &v);
    v.zoom += api.zoom_delta_for_scale(api.scale_denominator(h), n);
    api.set_view(h, &v);
}

fn fitJob(x: *Chart, f: Fit) void {
    const h = x.h orelse return;
    const old = Before.at(x, h);
    x.api.follow_set(h, 0);
    var v: core.View = .{};
    (if (f.detail) x.api.fit_chart else x.api.fit_all)(h, &v);
    x.api.set_view(h, &v);
    if (f.ease) old.glideOn();
}

fn closeJob(x: *Chart, _: void) void {
    x.close();
}

fn memoryJob(x: *Chart, _: void) void {
    if (x.h) |h| x.api.memory_warning(h);
}

fn placeJob(x: *Chart, a: std.mem.Allocator, p: [2]f64) chart.Failure!chart.Data {
    const h = try x.handle();
    var lon: f64 = 0;
    var lat: f64 = 0;
    x.api.screen_to_geo(h, @floatCast(p[0]), @floatCast(p[1]), &lon, &lat);
    return .{ .list = try a.dupe(chart.Data, &.{ .{ .number = lon }, .{ .number = lat } }) };
}

/// The paths of the open charts that an older engine made
fn loadingJob(x: *Chart, _: std.mem.Allocator, _: void) chart.Failure!chart.Data {
    return .{ .int = x.api.charts_loading(try x.handle()) };
}

fn soonerJob(x: *Chart, all: struct { []const [:0]const u8 }) void {
    x.sooner(all[0]);
}

fn openJob(x: *Chart, all: struct { []const [:0]const u8, usize }) void {
    x.open(all[0], all[1]);
}

fn outdatedJob(x: *Chart, a: std.mem.Allocator, _: void) chart.Failure!chart.Data {
    const h = try x.handle();
    var out: std.ArrayList(chart.Data) = .empty;
    for (0..x.api.charts_count(h)) |i| {
        const p = x.api.chart_outdated(h, @intCast(i)) orelse continue;
        try out.append(a, .{ .text = try a.dupe(u8, std.mem.span(p)) });
    }
    return .{ .list = out.items };
}

fn lackingJob(x: *Chart, a: std.mem.Allocator, _: void) chart.Failure!chart.Data {
    const h = try x.handle();
    var out: std.ArrayList(chart.Data) = .empty;
    var i: u32 = 0;
    while (x.api.chart_lacking(h, i)) |p| : (i += 1) try out.append(a, .{ .text = try a.dupe(u8, std.mem.span(p)) });
    return .{ .list = out.items };
}

fn refusedJob(x: *Chart, a: std.mem.Allocator, _: void) chart.Failure!chart.Data {
    const h = try x.handle();
    var out: std.ArrayList(chart.Data) = .empty;
    for (0..x.api.charts_refused(h)) |i| {
        var reason: [*:0]const u8 = "";
        const p = x.api.chart_refused(h, @intCast(i), &reason) orelse break;
        for ([_][*:0]const u8{ p, reason }) |t| try out.append(a, .{ .text = try a.dupe(u8, std.mem.span(t)) });
    }
    return .{ .list = out.items };
}

/// The directions that `water` gives, and its largest distance in points.
const water_ways = 48;
const max_water = 64;

const Water = struct { h: *core.Handle, spot: core.Spot, most: f32 };

fn waterSpot(x: *Chart, p: [3]f64) chart.Failure!Water {
    var w: Water = .{ .h = try x.handle(), .spot = .{}, .most = @floatCast(p[2]) };
    x.api.spot_at_logical(w.h, @floatCast(p[0]), @floatCast(p[1]), &w.spot);
    return w;
}

/// On the thread of the questions
fn waterJob(x: *Chart, a: std.mem.Allocator, w: Water) std.mem.Allocator.Error!chart.Data {
    var far: [water_ways]f32 = undefined;
    x.api.water_at_spot(w.h, &w.spot, w.most, &far, far.len);
    const out = try a.alloc(chart.Data, far.len);
    for (far, out) |f, *o| o.* = .{ .number = f };
    return .{ .list = out };
}

const Pin = struct { old: u32, new: Chart.Place };

fn pinJob(x: *Chart, p: Pin) void {
    drop(x, p.old);
    // `names` has as many rows, so there is room.
    x.places[x.now.pin_count] = p.new;
    x.now.pin_count += 1;
}

fn unpinJob(x: *Chart, id: u32) void {
    drop(x, id);
}

/// Takes the pin away. The last one goes to its row.
fn drop(x: *Chart, id: u32) void {
    const n = &x.now.pin_count;
    for (x.places[0..n.*], 0..) |p, i| if (p.id == id) {
        n.* -= 1;
        x.places[i] = x.places[n.*];
        // An unused row stays the same, so it makes no event.
        x.now.pins[n.*] = .{};
        return;
    };
}
