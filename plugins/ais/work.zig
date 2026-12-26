//! The ships around the boat, on the interface 1.0.0 of the plugins: it draws them, looks for
//! a collision, and gives the page "Ships around you" what it found out.
//!
//! `judge.zig` has the ruling and the words, and version 1 runs the same file. Here is only
//! what comes in and what goes out:
//!
//!   ruling    with each new report and each new value of the boat, so an alarm waits for no
//!             picture. One more time each second, as a ship gets old with no event
//!   drawing   once each second, and at once when an alarm begins or ends
//!
//! A ship is a triangle, a line of its heading, and a dashed line of its course, as long as
//! it travels in the time that the person set. An old one is an open triangle with no lines.
//!
//! Copyright (c) 2026 Jeremy Collins

const std = @import("std");
const kit = @import("kit");
const nav = @import("lk2");
const jdg = @import("judge.zig");
const vec = @import("vector.zig");
const distress = @import("distress.zig");
const boat = kit.boat;

const place = "navigation.position";
const course = "navigation.courseOverGroundTrue";
const speed = "navigation.speedOverGround";

/// Values of the boat that are older than this say nothing about a collision.
const max_own_age_s = 10;

/// One ship, as `judge.zig` wants it
const Target = struct {
    mmsi: u32 = 0,
    at: ?nav.Point = null,
    sog_mps: ?f64 = null,
    cog_deg: ?f64 = null,
    heading_deg: ?f64 = null,
    aton: bool = false,
    aton_type: ?u8 = null,
    virtual_aton: bool = false,
    off_position: ?bool = null,
    under_test: ?bool = null,
    age_ms: i64 = 0,
    name_buf: [32]u8 = undefined,
    name_len: usize = 0,

    pub fn name(t: *const Target) []const u8 {
        return t.name_buf[0..t.name_len];
    }
};

/// The last alarm did not go out, for example as the person took the right away.
var refused = false;

const Host = struct {
    pub fn monoMs() i64 {
        return @intFromFloat(boat.clock() * 1000);
    }
    pub fn alert(key: []const u8, level: jdg.Level, title: []const u8, text: []const u8, mmsi: u32) bool {
        const went = boat.alarm(key, switch (level) {
            .alarm => .alarm,
            .warning => .warning,
        }, title, text, @floatFromInt(mmsi));
        refused = !went;
        return went;
    }
    pub fn over(key: []const u8, text: []const u8) void {
        boat.alarmOver(key, text);
    }
    pub const log = boat.log;
};
const judge = jdg.Judge(Target, Host);

// No local variables: the stack of a module is small.
const fields = @typeInfo(boat.ShipField).@"enum".field_names.len;
/// As many as the core keeps. The antenna of a boat hears a tenth of it.
const most_heard = jdg.max_targets;
var raw: [most_heard * fields]f64 = undefined;
var order: [most_heard]u16 = undefined;
var far: [most_heard]f64 = undefined;
var list: [jdg.max_targets]Target = undefined;
var count: usize = 0;
var heard: usize = 0;
/// When `list` came, on the clock of `Host`
var came_ms: i64 = 0;
var set: jdg.Tuned = .{};
var said_buf: [2][160]u8 = undefined;
var said_len: usize = 0;
var said_state: boat.State = .starting;

export fn work_init() void {
    boat.status("main", .starting, "waiting for targets");
    _ = boat.shipsWatch(hear);
    ships();
    _ = boat.watch(&.{ place, course, speed }, rule);
    _ = boat.settingsWatch(tune);
    _ = boat.timer(1, true, second);
    tune();
}

/// The ships came one time, or a second went by with none. Before that, "0 targets" would
/// say that nobody is there, and end the words of the app about a stopped alarm.
var looked = false;

fn hear() void {
    looked = true;
    ships();
}
fn second() void {
    looked = true;
    tick();
}

// ---- What comes in

fn ships() void {
    const all = boat.ships(&raw);
    heard = all.len / fields;
    came_ms = Host.monoMs();
    for (order[0..heard], 0..) |*o, i| o.* = @intCast(i);
    if (heard > jdg.max_shown) {
        // Not all of them have a place on the chart, so the nearest come first.
        const me = own();
        for (0..heard) |i| {
            const lat = field(i, .lat);
            const lon = field(i, .lon);
            far[i] = if (me.at == null or lat == null or lon == null) std.math.inf(f64) else me.at.?.distanceTo(.{ .lat = lat.?, .lon = lon.? });
        }
        std.sort.pdq(u16, order[0..heard], {}, nearer);
    }
    count = heard;
    for (order[0..count], list[0..count]) |i, *t| read(t, i);
    rule();
}

fn field(i: usize, f: boat.ShipField) ?f64 {
    const x = raw[i * fields + @as(usize, @intCast(@backingInt(f)))];
    return if (std.math.isFinite(x)) x else null;
}

fn read(t: *Target, i: usize) void {
    const lat = field(i, .lat);
    const lon = field(i, .lon);
    const kind = field(i, .kind) orelse -1;
    const mmsi = field(i, .mmsi) orelse 0;
    t.* = .{
        .mmsi = @intFromFloat(mmsi),
        .at = if (lat != null and lon != null) .{ .lat = lat.?, .lon = lon.? } else null,
        .sog_mps = field(i, .speed),
        .cog_deg = field(i, .course),
        .heading_deg = field(i, .heading),
        .aton = flag(i, .aid) orelse false,
        .aton_type = if (kind >= 0 and kind < 256) @intFromFloat(kind) else null,
        .virtual_aton = flag(i, .virtual) orelse false,
        .off_position = flag(i, .off_place),
        .under_test = flag(i, .@"test"),
        .age_ms = @intFromFloat((field(i, .age) orelse 0) * 1000),
    };
    t.name_len = boat.shipName(mmsi, &t.name_buf).len;
}

fn flag(i: usize, f: boat.ShipField) ?bool {
    return (field(i, f) orelse return null) != 0;
}

fn nearer(_: void, a: u16, b: u16) bool {
    return if (far[a] == far[b]) a < b else far[a] < far[b];
}

fn own() jdg.Own {
    var p: [2]f64 = undefined;
    const at: ?nav.Point = if (boat.age(place) <= max_own_age_s and boat.position(&p).len == 2) .{ .lat = p[0], .lon = p[1] } else null;
    return .{ .at = if (at) |x| (if (x.valid()) x else null) else null, .sog_mps = fresh(speed), .cog_deg = fresh(course) };
}

fn fresh(path: []const u8) ?f64 {
    if (!(boat.age(path) <= max_own_age_s) or boat.healthOf(path) == .none) return null;
    const x = boat.value(path);
    return if (std.math.isFinite(x)) x else null;
}

/// The settings of the person, in the units of `judge.zig`
fn tune() void {
    set = .{
        .cpa_limit_m = number("cpa_limit", 926),
        .tcpa_limit_s = number("tcpa_limit", 10) * 60,
        .cpa_alarm = number("cpa_alarm", 1) != 0,
        .vector_seconds = number("vector_min", 6) * 60,
        .min_sog_mps = number("min_sog", 0) * nav.nm_m / 3600,
    };
    tick();
}

fn number(key: []const u8, or_else: f64) f64 {
    var buf: [32]u8 = undefined;
    return std.fmt.parseFloat(f64, boat.setting(key, &buf)) catch or_else;
}

// ---- The ruling

/// The ships with an alarm, in one number
var dangers: u64 = 0;

fn rule() void {
    const now = Host.monoMs();
    for (list[0..count]) |*t| t.age_ms += now - came_ms;
    came_ms = now;
    judge.evaluate(list[0..count], own(), set);
    var sum: u64 = 0;
    for (list[0..count]) |*t| {
        const g = judge.gateOf(t.mmsi) orelse continue;
        if (g.in_gate) sum +%= std.hash.int(@as(u64, t.mmsi));
    }
    if (sum == dangers) return;
    dangers = sum;
    draw();
}

fn tick() void {
    // The boat moves on, so another ship can be nearer now.
    if (heard > jdg.max_shown) ships() else rule();
    draw();
}

// ---- What goes out

/// What one ship has on the chart
const Drawn = struct {
    mmsi: u32 = 0,
    seen: bool = false,
    sign: kit.Sign = .{ .sign = .ship, .color = .ship },
    heading: kit.Line = .{ .color = .ship, .width = vec.line_width_pt },
    way: kit.Line = .{ .color = .ship, .width = vec.line_width_pt, .dash = true },
    /// Of the words on its card
    words: u64 = 0,

    fn hide(d: *Drawn) void {
        d.sign.hide();
        d.heading.hide();
        d.way.hide();
        d.* = .{};
    }
};
var drawn: [jdg.max_shown]Drawn = @splat(.{});
/// Four numbers for each ship, as `ships-judge` wants them
var found: [jdg.max_shown * 4]f64 = undefined;

fn draw() void {
    for (&drawn) |*d| d.seen = false;
    // The ones that left go first, so there is a place for each new one.
    for (list[0..count]) |*t| if (shows(t) != null) {
        if (slot(t.mmsi)) |d| d.seen = true;
    };
    for (&drawn) |*d| if (d.mmsi != 0 and !d.seen) d.hide();

    var n: usize = 0;
    for (list[0..count]) |*t| {
        const g = shows(t) orelse continue;
        const d = slot(t.mmsi) orelse free() orelse continue;
        d.mmsi = t.mmsi;
        d.seen = true;
        if (t.aton) aid(d, t) else ship(d, t, g);
        card(d, t, g);
        const sol = g.sol;
        found[n..][0..4].* = .{
            @floatFromInt(t.mmsi),
            if (sol) |s| s.cpa_m else std.math.nan(f64),
            if (sol) |s| s.tcpa_s orelse std.math.nan(f64) else std.math.nan(f64),
            @floatFromInt(@backingInt(state(t, g))),
        };
        n += 4;
    }
    _ = boat.shipsJudge(found[0..n]);
    say();
}

fn shows(t: *const Target) ?*const judge.Gate {
    const g = judge.gateOf(t.mmsi) orelse return null;
    return if (g.placed and judge.visible(t, g, set)) g else null;
}
fn slot(mmsi: u32) ?*Drawn {
    for (&drawn) |*d| if (d.mmsi == mmsi) return d;
    return null;
}
fn free() ?*Drawn {
    return slot(0);
}

fn state(t: *const Target, g: *const judge.Gate) boat.ShipState {
    if (g.in_gate or (distress.kind(t.mmsi) != null and !(t.under_test orelse false))) return .danger;
    if (t.aton and (t.off_position orelse false)) return .warning;
    return if (judge.isOld(t)) .old else .fine;
}

/// It stays red when it is old, as silence ends no danger.
fn ship(d: *Drawn, t: *const Target, g: *const judge.Gate) void {
    const at = t.at.?;
    // Somebody waits there. It keeps its sign when it is old: the search begins at the last
    // place.
    if (distress.kind(t.mmsi) != null) return sign(d, t, .distress, .danger, 0, false);
    const old = judge.isOld(t);
    const color: boat.Color = if (g.in_gate) .danger else .ship;
    sign(d, t, .ship, color, t.heading_deg orelse t.cog_deg orelse 0, old);
    // A ship that sends no heading has no line for it: its course is another thing.
    line(&d.heading, color, if (old) null else vec.ray(at, t.heading_deg, vec.heading_line_m));
    line(&d.way, color, if (old) null else vec.ray(at, t.cog_deg, vec.vectorLengthFor(t.sog_mps orelse 0, set.vector_seconds)));
}

/// One that left its place is a danger in the wrong place, so it has the color of a warning.
fn aid(d: *Drawn, t: *const Target) void {
    sign(d, t, if (t.virtual_aton) .virtual_aid else .aid, if (t.off_position orelse false) .warning else .ship, 0, judge.isOld(t));
}

fn sign(d: *Drawn, t: *const Target, what: boat.Sign, color: boat.Color, turn: f64, old: bool) void {
    const s = &d.sign;
    if (s.sign != what) {
        s.hide();
        s.sign = what;
    }
    const new = s.item == .none;
    s.paint(color);
    s.grow(old);
    s.show(t.at.?.lat, t.at.?.lon, turn);
    if (!new) return;
    d.words = 0;
    boat.itemShip(s.item, @floatFromInt(t.mmsi));
}

fn line(l: *kit.Line, color: boat.Color, ray: ?[2]nav.Point) void {
    l.paint(color);
    const r = ray orelse return l.hide();
    l.show(&.{ r[0].lat, r[0].lon, r[1].lat, r[1].lon });
}

var pick: judge.Pick = undefined;
var row_buf: [512]u8 = undefined;
var lines: [8][]const u8 = undefined;

fn card(d: *Drawn, t: *const Target, g: *const judge.Gate) void {
    pick = .{};
    if (t.aton) pick.aid(t) else pick.vessel(t, g.sol);
    const title = pick.title(t);
    var hash = std.hash.Wyhash.init(1);
    hash.update(title);
    var room: usize = 0;
    var n: usize = 0;
    for (pick.rows()) |row| {
        const l = std.fmt.bufPrint(row_buf[room..], "{s}: {s}", .{ row[0], row[1] }) catch break;
        hash.update(l);
        room += l.len;
        lines[n] = l;
        n += 1;
    }
    const words = hash.final() | 1;
    if (words == d.words) return;
    d.words = words;
    boat.itemCard(d.sign.item, title, lines[0..n]);
}

/// The line about all of them. It goes out when it is new.
fn say() void {
    if (!looked) return;
    const r = judge.report(&said_buf[1], list[0..count], heard, own(), set);
    var now: boat.State = switch (r.state) {
        .running => .running,
        .degraded => .waiting,
        .notice => .notice,
    };
    var words = r.text;
    // The person trusts an alarm that cannot ring.
    if (refused) {
        now = .notice;
        words = "Ships cannot raise an alarm";
    }
    if (now == said_state and std.mem.eql(u8, words, said_buf[0][0..said_len])) return;
    said_state = now;
    said_len = words.len;
    @memmove(said_buf[0][0..words.len], words);
    boat.status("main", now, words);
}
