//! AIS: draws the other traffic and alarms on a close approach.
//!
//! Up to three overlay objects per target:
//!
//!   t<mmsi>       the triangle, rotated to heading, else course over ground
//!   t<mmsi>/hdg   the heading line, solid
//!   t<mmsi>/vec   the speed vector, dashed, as long as `vector_min` says
//!
//! `draw` describes every target it wants on the chart once a second, and the
//! library takes off what it did not describe. A target that stops reporting,
//! slows under the gate or drops its heading loses exactly what it stopped
//! earning, and this file keeps no memory of what is drawn.
//!
//! TWO PATHS. `onUpdate` decides and `draw` renders. Every report that arrives
//! is run through the gate at once, whatever rate the chart is being drawn at;
//! `draw` colours each target from the decision waiting for it in `gates`. A
//! decision taken in `draw` would run at whatever rate suits the picture, and
//! the picture is not what a collision alarm answers to.
//!
//! The targets dialog is on the deciding path too. A row is the ruling in
//! `gates` written out, so `evaluate` fills it and the mariner reads the same
//! set the chart is coloured from. The rows keep coming while the chart grant
//! is off, because a table is data and filling one is not something a plugin
//! asks permission for.
//!
//! AGE. The library ages each report, also when nothing arrives any more. In
//! age.zig are the two limits: a target first gets the look of an old one, and
//! then it goes.
//!
//! AIDS TO NAVIGATION share the store and nothing else. A buoy is not going
//! anywhere, so it gets one object — a diamond, broken open when the aid is
//! virtual — with no CPA, no vector and no heading line, and it ages on its own
//! slower clock. A physical aid that reports itself off station raises one
//! warning.
//!
//! SETTINGS, all applied hot, all declared in config.zig: the gate's two
//! limits, the alarm switch, the vector time, and the speed under which a
//! vessel is not drawn. The library redraws on a change, so a new limit shows
//! in that same call rather than at the next report.
//!
//! THE ALARM. Every drawn vessel is run against own ship through cpa.zig. A
//! target inside `cpa_limit` and less than `tcpa_limit` ahead is drawn
//! `target_danger` and raises one alarm. The gate state is per MMSI, in
//! `gates` below: the alarm fires on the edge into the gate and re-arms only
//! after that target leaves it. The edge is what holds the alarm to one however
//! often the values arrive. The alert is keyed on the MMSI, so the host holds
//! one alert per vessel and a mariner who silences one has silenced that
//! vessel. The body names the vessel and nothing that moves; CPA and TCPA are
//! on the chart and in the dialog, live.
//!
//! WITHOUT OWN POSITION there is no relative motion to compute, which is why
//! own ship's three values are optional inputs: the traffic is still drawn,
//! nothing is flagged, and the status line says degraded. The same holds while the
//! boat moves and its course is missing, and then the chart says it. A ship that
//! has an alarm keeps it: a value that is missing ends no danger.

const std = @import("std");
const lk = @import("lk2");
const cpa = @import("cpa.zig");
const vec = @import("vector.zig");
const cfg = @import("config.zig");
const jdg = @import("judge.zig");
const distress = @import("distress.zig");
const targets = @import("targets.zig");

comptime {
    lk.plugin(@This());
}

pub const Settings = cfg.groups;

/// The targets dialog: the same set this file draws, in a sortable table, with
/// the alarmed vessels held at the top by their band. Declared in targets.zig;
/// named here because the library reads the plugin's root for what it declares.
/// `evaluate` fills it.
pub const Targets = targets.Targets;

// ---- the numbers, all in one place -----------------------------------------

/// Own ship values older than this are not usable for a CPA. Longer than the
/// library's 5 s window on purpose: a fix a few seconds old still gives a CPA
/// worth acting on, and v1 of this plugin used the same number.
const max_own_age_ms: i64 = 10_000;

pub const inputs = struct {
    /// The traffic. The library records each snapshot and ages it; an empty
    /// sea is not a missing instrument, so this never holds the draw back.
    ///
    /// `turns` has the ages at which a target gets its old look and at which
    /// `visible` stops drawing it, so the library wakes this plugin the moment
    /// one crosses its own limit. A target that stops reporting turns old and
    /// leaves the chart and the dialog together, whether or not any other
    /// target is still being heard.
    pub const traffic = lk.subscribeAis(.{
        .max = jdg.max_targets,
        .turns = turns,
    });

    /// Own ship. All three are optional: the CPA needs them and the drawing
    /// does not, so a boat with no GPS still sees the traffic.
    pub const boat = lk.subscribePosition("navigation.position", .{
        .optional = true,
        .max_age_ms = max_own_age_ms,
    });
    pub const sog = lk.subscribeNumber("navigation.speedOverGround", .{
        .optional = true,
        .max_age_ms = max_own_age_ms,
    });
    pub const cog = lk.subscribeNumber("navigation.courseOverGroundTrue", .{
        .optional = true,
        .max_age_ms = max_own_age_ms,
    });
};

fn turns(t: *const lk.Target) [2]i64 {
    const l = judge.limitsOf(t);
    return .{ l.old_ms, l.gone_ms };
}

// ---- the ruling

/// What `judge.zig` needs of Lookout
const Host = struct {
    pub const monoMs = lk.monoMs;
    pub fn alert(key: []const u8, level: jdg.Level, title: []const u8, text: []const u8, _: u32) bool {
        return lk.alertKeyed(key, switch (level) {
            .alarm => .alarm,
            .warning => .warning,
        }, title, text) >= 0;
    }
    pub fn over(key: []const u8, text: []const u8) void {
        _ = lk.clearAlertSaying(key, text);
    }
    pub fn log(text: []const u8) void {
        lk.log(.warn, "{s}", .{text});
    }
};
const judge = jdg.Judge(lk.Target, Host);

// ---- lifecycle ---------------------------------------------------------------

/// Every input is optional, so the library has nothing to name while it waits.
/// Say what this plugin is waiting for.
pub fn onStart(_: lk.raw.Start) !void {
    lk.say(.starting, "waiting for targets", .{});
}

/// A settings change is applied by the library, which then redraws. The gate
/// is re-run first, so the new limits rule that redraw rather than the next
/// report. The line is what a mariner's change looks like in the host log.
pub fn onSettings() void {
    const s = cfg.now();
    lk.log(.info, "settings: cpa {d:.0} m, tcpa {d:.0} s, alarm {}, vector {d:.0} s, min sog {d:.2} m/s", .{
        s.cpa_limit_m,
        s.tcpa_limit_s,
        s.cpa_alarm,
        s.vector_seconds,
        s.min_sog_mps,
    });
    evaluate();
}

// ---- the decision ----------------------------------------------------------

/// New values have landed: own ship's position, or the whole AIS set.
pub fn onUpdate() void {
    evaluate();
}

/// Run every target against own ship. This is where the alarm is raised (`judge.zig`), and
/// where the rows of the dialog come from, so the table and the chart cannot disagree about
/// which vessel is dangerous.
fn evaluate() void {
    const set = cfg.now();
    const boat = own();
    const all = inputs.traffic.targets();
    judge.evaluate(all, boat, set);
    if (!Targets.isOpen()) return;
    for (all) |*t| {
        const g = judge.gateOf(t.mmsi) orelse continue;
        if (!judge.visible(t, g, set)) continue;
        if (t.aton) targets.aid(t, t.at.?, boat.at, judge.isOld(t)) else targets.vessel(t, t.at.?, boat.at, g.sol, g.in_gate, judge.isOld(t));
    }
}

fn own() jdg.Own {
    return .{ .at = inputs.boat.fresh(), .sog_mps = inputs.sog.fresh(), .cog_deg = inputs.cog.fresh() };
}

// ---- the scene ----------------------------------------------------------------

pub fn draw(c: *lk.Chart) void {
    const set = cfg.now();
    const all = inputs.traffic.targets();
    for (all) |*t| {
        // A target with no gate is one the table had no room for. It is not
        // drawn, exactly as it is not judged.
        const g = judge.gateOf(t.mmsi) orelse continue;
        if (!judge.visible(t, g, set)) continue;
        if (t.aton) drawAid(c, t, t.at.?) else drawVessel(c, t, t.at.?, g, set);
    }
    var buf: [160]u8 = undefined;
    const r = judge.report(&buf, all, inputs.traffic.heard(), own(), set);
    switch (r.state) {
        .running => c.status("{s}", .{r.text}),
        .degraded => c.degraded("{s}", .{r.text}),
        .notice => c.notice("{s}", .{r.text}),
    }
}

/// One vessel: the triangle, its heading line and its speed vector, coloured
/// by the ruling already in its gate. An old one is an open triangle with a
/// cross and has no lines: nobody knows where it points or goes now. It stays
/// red when it was dangerous, as silence ends no danger.
fn drawVessel(
    c: *lk.Chart,
    t: *const lk.Target,
    at: lk.Point,
    g: *const judge.Gate,
    set: cfg.Tuned,
) void {
    const sol = g.sol;
    const in_gate = g.in_gate;
    const color: lk.Color = if (in_gate) .target_danger else .target;
    var idb: [id_len]u8 = undefined;
    var pick: judge.Pick = .{};
    pick.vessel(t, sol);
    const old = judge.isOld(t);
    // Somebody waits there. It is always red, and it keeps its sign when it is old:
    // the last place is where the search begins. Its words say the age.
    if (distress.kind(t.mmsi) != null) {
        c.symbol(objectId(&idb, t.mmsi, .symbol), .distress, at, .{
            .color = .target_danger,
            .pick = .{ .title = pick.title(t), .rows = pick.rows() },
        });
        return;
    }
    c.symbol(objectId(&idb, t.mmsi, .symbol), if (old) .target_old else .target, at, .{
        .color = color,
        // Heading is where the hull points and course over ground is where it
        // is going. The symbol claims the first, falls back to the second, and
        // to north when the target reports neither.
        .rot_deg = t.heading_deg orelse t.cog_deg orelse 0,
        .pick = .{ .title = pick.title(t), .rows = pick.rows() },
    });
    if (old) return;
    // The heading line takes the reported heading alone: a line the target did
    // not claim is a course, not a heading.
    if (vec.ray(at, t.heading_deg, vec.heading_line_m)) |line| {
        c.line(objectId(&idb, t.mmsi, .hdg), &line, .{
            .color = color,
            .width_pt = vec.line_width_pt,
        });
    }
    const reach = vec.vectorLengthFor(t.sog_mps orelse 0, set.vector_seconds);
    if (vec.ray(at, t.cog_deg, reach)) |line| {
        c.line(objectId(&idb, t.mmsi, .vec), &line, .{
            .color = color,
            .width_pt = vec.line_width_pt,
            .dash = true,
        });
    }
}

/// One aid to navigation: the diamond, broken open when the aid is virtual, and
/// open with a cross when it is old.
fn drawAid(c: *lk.Chart, t: *const lk.Target, at: lk.Point) void {
    var idb: [id_len]u8 = undefined;
    var pick: judge.Pick = .{};
    pick.aid(t);
    c.symbol(
        objectId(&idb, t.mmsi, .symbol),
        if (judge.isOld(t)) .aton_old else if (t.virtual_aton) .aton_virtual else .aton,
        at,
        .{
            // An aid that has drifted off its charted position is a hazard in
            // the wrong place: it takes the warning colour.
            .color = if (t.off_position orelse false) .warning else .target,
            .pick = .{ .title = pick.title(t), .rows = pick.rows() },
        },
    );
}

// ---- what the mariner reads ------------------------------------------------

/// Overlay object ids: `t` and the MMSI for the symbol, plus `/hdg` and `/vec`
/// for the two lines. The host namespaces them per plugin. Longest is
/// "t" + 10 digits + "/hdg" = 15.
const id_len = 16;

const Id = enum {
    symbol,
    hdg,
    vec,

    fn suffix(self: Id) []const u8 {
        return switch (self) {
            .symbol => "",
            .hdg => "/hdg",
            .vec => "/vec",
        };
    }
};

fn objectId(buf: *[id_len]u8, mmsi: u32, which: Id) []const u8 {
    return std.fmt.bufPrint(buf, "t{d}{s}", .{ mmsi, which.suffix() }) catch buf[0..0];
}
