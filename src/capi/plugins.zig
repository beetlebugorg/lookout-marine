//! The plugin half of the C ABI (see include/lookout-plugins.h): the alerts, the
//! overlay, the ships, and what the core does for a plugin that the shell runs.
//!
//! Every entry point here exists in a build with -Dplugins=false and returns the
//! empty answer, so one shell binary serves both builds.

const std = @import("std");
const owned = @import("owned");

const lk = @import("../root.zig");
const capi = @import("../capi.zig");
const pl = @import("plugins");

const lookout = capi.lookout;
const gpa = capi.gpa;
const locked = capi.locked;
const capi_io = capi.capi_io;
const plugins_enabled = capi.plugins_enabled;
const phost = capi.phost;

/// Acknowledge one alert: the alarm stops sounding and the alert stays listed
/// until the condition clears. One alert, not one class of them. 0 on success,
/// -1 when no alert holds that id.
export fn lookout_plugin_alert_ack(h: ?*lookout, id: u64) c_int {
    if (comptime !plugins_enabled) return -1;
    const l = locked(h);
    defer l.apiUnlock();
    const ps = l.plugins orelse return -1;
    return if (ps.br.ackAlert(id)) 0 else -1;
}

/// Where the vessel is that an alert is about. 1, its place, and the seconds since it
/// said that, or 0 when the alert is about no vessel, or nobody knows where it is.
export fn lookout_alert_place(h: ?*lookout, id: u64, lon: ?*f64, lat: ?*f64, age: ?*f64) c_int {
    if (comptime !plugins_enabled) return 0;
    const l = locked(h);
    defer l.apiUnlock();
    const ps = l.plugins orelse return 0;
    const at = ps.br.alertPlace(id, phost.broker.wallMs()) orelse return 0;
    if (lon) |p| p.* = at.lon;
    if (lat) |p| p.* = at.lat;
    if (age) |p| p.* = @as(f64, @floatFromInt(at.age_ms)) / 1000;
    return 1;
}

/// One overlay object, as a hit test or an id lookup answers. `id` is
/// NUL-terminated and can go straight back to `lookout_overlay_info`; `info`
/// is the pick payload, NULL when the object carries none. `lon`/`lat` are
/// where the object draws NOW. Every pointer is borrowed until the next
/// overlay call.
pub const lookout_overlay_obj = extern struct {
    id: ?[*:0]const u8,
    id_len: usize,
    info: ?[*]const u8,
    info_len: usize,
    lon: f64,
    lat: f64,
};

fn fillObj(out: *lookout_overlay_obj, hit: lk.OverlayHit) void {
    owned.fill(lookout_overlay_obj, out, .{
        .id = hit.id.ptr,
        .id_len = hit.id.len,
        .info = if (hit.info.len > 0) hit.info.ptr else null,
        .info_len = hit.info.len,
        .lon = hit.at[0],
        .lat = hit.at[1],
    });
}

/// The overlay symbol nearest a LOGICAL point, with its id and anchor: 1 when
/// one answers, 0 when none is within about 14 pt. A shell pins an info bubble
/// to that id and follows it with lookout_overlay_info.
export fn lookout_overlay_hit(h: ?*lookout, x_pt: f32, y_pt: f32, out: *lookout_overlay_obj) c_int {
    const l = locked(h);
    defer l.apiUnlock();
    const hit = l.overlayHit(x_pt, y_pt) orelse return 0;
    fillObj(out, hit);
    return 1;
}

/// What that object says now: 1 while it exists, 0 once it is gone (the
/// target aged out, or its plugin stopped). The payload and the anchor are
/// current, so a pinned bubble re-reads both every render tick.
export fn lookout_overlay_info(h: ?*lookout, id: [*:0]const u8, out: *lookout_overlay_obj) c_int {
    const l = locked(h);
    defer l.apiUnlock();
    const hit = l.overlayInfo(std.mem.span(id)) orelse return 0;
    fillObj(out, hit);
    return 1;
}

// ---- plugins that the shell runs --------------------------------------------------

/// A place for a plugin that the shell runs, with the rights that the person gave. 1,
/// or 0 when `grants` is not good or there is no room.
export fn lookout_guest_open(h: ?*lookout, id: [*:0]const u8, grants: [*]const u8, len: usize) c_int {
    const l = locked(h);
    defer l.apiUnlock();
    l.guestOpen(std.mem.span(id), grants[0..len]) catch |e| {
        std.log.warn("plugin {s}: {s}", .{ id, @errorName(e) });
        return 0;
    };
    return 1;
}

/// The plugin ended (0), or it had a `fault`: it starts again by itself (1), or it does not (2).
export fn lookout_guest_close(h: ?*lookout, id: [*:0]const u8, fault: c_int) void {
    if (comptime !plugins_enabled) return;
    const l = locked(h);
    defer l.apiUnlock();
    if (l.plugins) |ps| ps.guests.close(std.mem.span(id), switch (fault) {
        0 => null,
        1 => .again,
        else => .by_hand,
    });
}

/// One call of it. `what` is a LOOKOUT_GUEST_*. -1 when it is refused.
export fn lookout_guest_call(
    h: ?*lookout,
    id: [*:0]const u8,
    what: c_int,
    handle: i64,
    text: [*]const u8,
    text_len: usize,
    more: [*]const u8,
    more_len: usize,
    out: ?[*]u8,
    out_cap: usize,
) i64 {
    if (comptime !plugins_enabled) return -1;
    const l = locked(h);
    defer l.apiUnlock();
    const ps = l.plugins orelse return -1;
    const verb = std.enums.fromInt(phost.Serve, what) orelse return -1;
    return ps.guests.call(std.mem.span(id), verb, handle, text[0..text_len], more[0..more_len], if (out) |o| o[0..out_cap] else &.{});
}

const lookout_guest_event = extern struct {
    id: [*]const u8,
    id_len: usize,
    handle: i64,
    kind: c_int,
    status: c_int,
    data: [*]const u8,
    len: usize,
};

/// The next thing that happened to a connection. 1, or 0 when there is no more.
/// Borrowed until the next call.
export fn lookout_guest_next(h: ?*lookout, out: *lookout_guest_event) c_int {
    if (comptime !plugins_enabled) return 0;
    const l = locked(h);
    defer l.apiUnlock();
    const ps = l.plugins orelse return 0;
    const n = ps.guests.next() orelse return 0;
    out.* = .{ .id = n.id.ptr, .id_len = n.id.len, .handle = n.handle, .kind = @backingInt(n.kind), .status = n.status, .data = n.data.ptr, .len = n.data.len };
    return 1;
}

const lookout_ship = extern struct {
    mmsi: u32,
    /// -1 for no kind
    kind: c_int,
    aid: u8,
    virtual: u8,
    off_place: u8,
    distress: u8,
    @"test": u8,
    name_len: u8,
    name: [phost.aisstore.max_name]u8,
    /// NaN for a value that is not known
    lat: f64,
    lon: f64,
    speed: f64,
    course: f64,
    heading: f64,
    age: f64,
};

/// The ships and marks that AIS brought, `cap` at most. The result is how many there
/// are. `seq` moves with each change.
export fn lookout_ships(h: ?*lookout, out: ?[*]lookout_ship, cap: usize, seq: ?*u64) usize {
    if (comptime !plugins_enabled) return 0;
    const l = locked(h);
    defer l.apiUnlock();
    const ps = l.plugins orelse return 0;
    if (seq) |s| s.* = ps.ais.seq();
    const to = (out orelse return ps.ais.count())[0..cap];
    const all = ps.ais.snapshot(gpa) catch return 0;
    defer gpa.free(all);
    const now = phost.broker.wallMs();
    const nan = std.math.nan(f64);
    for (all[0..@min(all.len, cap)], to[0..@min(all.len, cap)]) |t, *o| {
        o.* = .{
            .mmsi = t.mmsi,
            .kind = if (t.aton_type) |k| k else -1,
            .aid = @intFromBool(t.aton),
            .virtual = @intFromBool(t.virtual_aton),
            .off_place = @intFromBool(t.off_position orelse false),
            .distress = @intFromBool(phost.aisstore.isDistress(t.mmsi)),
            .@"test" = @intFromBool(t.under_test orelse false),
            .name_len = t.name_len,
            .name = t.name_buf,
            .lat = t.lat orelse nan,
            .lon = t.lon orelse nan,
            .speed = t.sog orelse nan,
            .course = t.cog orelse nan,
            .heading = t.heading orelse nan,
            .age = @as(f64, @floatFromInt(t.ageMs(now))) / 1000,
        };
    }
    return all.len;
}

/// Drawings of the shell on the chart, under the name `source`. 1, or 0 when the text
/// is not a batch or there is no room for more.
export fn lookout_overlay_draw(h: ?*lookout, source: [*:0]const u8, json: [*]const u8, len: usize) c_int {
    const l = locked(h);
    defer l.apiUnlock();
    return @intFromBool(l.overlayDraw(std.mem.span(source), json[0..len]));
}

/// All drawings of `source` go.
export fn lookout_overlay_clear(h: ?*lookout, source: [*:0]const u8) void {
    const l = locked(h);
    defer l.apiUnlock();
    l.overlayClear(std.mem.span(source));
}

// ---- reading the alerts ----------------------------------------

pub const lookout_alerts = pl.Alerts;
pub const lookout_alert = pl.Alert;

fn count(out_n: ?*usize, n: usize) void {
    if (out_n) |p| p.* = n;
}

/// Read the alerts. See lookout-plugins.h.
export fn lookout_alerts_read(h: ?*lookout) ?*lookout_alerts {
    if (comptime !plugins_enabled) return null;
    const l = locked(h);
    defer l.apiUnlock();
    const ps = l.plugins orelse return null;
    const out = lookout_alerts.init(gpa) catch return null;
    ps.br.alertsRead(out) catch {
        out.free();
        return null;
    };
    return out;
}

export fn lookout_alerts_free(a: ?*lookout_alerts) void {
    if (a) |x| x.free();
}

/// Bumps on every change to the set. Re-read when it moves.
export fn lookout_alerts_seq(a: ?*const lookout_alerts) u64 {
    const x = a orelse return 0;
    return x.seq;
}

/// Every alert raised and not yet seen off, most urgent first.
export fn lookout_alerts_all(a: ?*const lookout_alerts, out_n: ?*usize) ?[*]const *const lookout_alert {
    const x = a orelse {
        count(out_n, 0);
        return null;
    };
    count(out_n, x.rows.len);
    return x.rows.ptr;
}
