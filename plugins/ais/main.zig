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
const aton = @import("aton.zig");
const age = @import("age.zig");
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

/// As many as Lookout keeps (`max_targets` in src/plugin/aisstore.zig). Each one is
/// judged: a limit here would hide a ship that comes behind boats that do not.
const max_targets: usize = 4096;

/// The most on the chart and in the dialog, as the library has no room for more. The
/// ones with an alarm go first, and then the nearest.
const max_shown: usize = 256;

/// The buffer that names a target with no reported name: "AtoN " or "MMSI "
/// and up to ten digits. A name the target did report is the library's, capped
/// at 32 bytes, and is used as it comes.
const max_name = 34;

/// The buffer an alert's dedup key is written into: a condition name and up to
/// ten digits of MMSI.
const max_key = 24;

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
        .max = max_targets,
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

fn limitsOf(t: *const lk.Target) age.Limits {
    return if (distress.kind(t.mmsi) != null) age.of_distress else age.limits(t.aton, t.sog_mps);
}

fn turns(t: *const lk.Target) [2]i64 {
    const l = limitsOf(t);
    return .{ l.old_ms, l.gone_ms };
}

// ---- state that outlives one pass ------------------------------------------

/// What this plugin decided about one MMSI, and what it remembers between
/// decisions. Where the target is and how old its report is are the library's;
/// what is here is this plugin's own ruling on it, which `draw` renders.
const Gate = struct {
    mmsi: u32 = 0,
    /// True while the target is inside the danger gate. The alarm fires on the
    /// false→true edge only.
    in_gate: bool = false,
    /// In the gate for its distance alone, as nobody knows where it goes.
    beside: bool = false,
    /// The alarm of this approach went out.
    alarmed: bool = false,
    /// The alarm of this beacon says that nobody knows where it is.
    lost: bool = false,
    /// Lookout holds an alarm of this vessel. It outlives `alarmed`: a vessel at
    /// the edge of the limit leaves the gate and comes back, and the answer of
    /// the mariner holds for as long as that goes on.
    held: bool = false,
    /// It was inside the limit since that alarm.
    entered: bool = false,
    /// How long the two have been past each other.
    over: cpa.Over = .{},
    /// True once the off-position warning has gone out for this aid. Cleared
    /// when it reports itself back on station.
    warned: bool = false,
    /// True while a ship that the speed limit hides shows for its alarm. See
    /// `staysShown`.
    shown: bool = false,
    /// It has one of the `max_shown` places.
    placed: bool = false,
    /// In the snapshot the last evaluation walked. Scratch for one pass.
    seen: bool = false,
    /// The approach the last evaluation solved, or null when own ship's fix
    /// would not allow one. The triangle's colour, the hover and the table row
    /// all read this, so none of the three can disagree with the alarm.
    sol: ?cpa.Solution = null,
};

var gates: [max_targets]Gate = undefined;
var n_gates: usize = 0;

/// Where the gate of an MMSI is, plus one, by a hash of the MMSI. 0 is an empty place.
/// With thousands of ships, a walk along `gates` for each of them takes too long.
var gate_at: [2 * max_targets]u16 = @splat(0);

/// The ships and aids that belong on the chart and got no place in it.
var left_out: usize = 0;

/// When a refused alarm may be tried again, on the monotonic clock.
var alarm_again_ms: i64 = 0;

/// The same for a beacon: a refused ship must not make a person wait.
var beacon_again_ms: i64 = 0;

/// Set once when the table has overflowed, so the warning is logged once
/// rather than on every evaluation forever.
var table_full_logged: bool = false;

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
    const s = cfg.Tuned.now();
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

/// Run every target against own ship and leave the ruling in its gate.
///
/// This is where the alarm is raised. The gate's edge is what holds one
/// approach to one alarm: the reports arrive faster than the chart is drawn,
/// and a target that stays inside the gate is already accounted for.
fn evaluate() void {
    const set = cfg.Tuned.now();
    const own = ownShip();
    const here = inputs.boat.fresh();

    // The ones that left go first, so there is a gate for each target.
    for (gates[0..n_gates]) |*g| g.seen = false;
    for (inputs.traffic.targets()) |*t| if (gateOf(t.mmsi)) |g| {
        g.seen = true;
    };
    prune();
    for (inputs.traffic.targets()) |*t| {
        const g = gateFor(t.mmsi) orelse continue;
        g.seen = true;
        g.sol = null;

        if (distress.kind(t.mmsi) != null) checkBeacon(t, g);

        // Off the chart, and out of the gate: a target that has stopped
        // reporting or lost its position may alarm again when it comes back.
        if (!known(t)) {
            g.in_gate = false;
            if (distress.kind(t.mmsi) == null) g.alarmed = false;
            g.shown = false;
            continue;
        }
        if (t.aton) {
            checkAid(t, g);
            continue;
        }
        const at = t.at.?;
        const ship = cpa.State.from(at.lat, at.lon, t.sog_mps, t.cog_deg orelse t.heading_deg);
        const sol = if (own != null and ship != null) cpa.solve(own.?, ship.?) else null;
        g.sol = sol;

        // With the alarm switched off there is no danger colour either: the
        // mariner chose silence, and a red triangle nobody hears is worse than
        // no red triangle.
        //
        // An old ship that was in the gate stays in it until it goes. Own ship
        // moves on and the last report does not, so the numbers soon say that the
        // danger is past, and nobody knows that. Nor does anybody know it while a
        // position or a course is missing.
        //
        // A ship that moves and sends no course has no nearest point that we can
        // solve. It is not farther than the ship is now, so inside the limit the
        // distance is enough. It ends a quarter outside of it.
        const range = if (own != null and ship == null) here.?.distanceTo(at) else null;
        const beside = if (range) |m| m < set.cpa_limit_m or (g.beside and m < set.cpa_limit_m * 1.25) else false;
        const near = beside or if (sol) |s| s.dangerous(set.cpa_limit_m, set.tcpa_limit_s) else false;
        const kept = g.in_gate and (isOld(t) or (sol == null and !(g.beside and range != null)));
        const in_gate = set.cpa_alarm and (near or kept);
        g.beside = beside or (kept and g.beside);
        g.in_gate = in_gate;
        if (distress.kind(t.mmsi) != null) {
            // It has its alarm already. See `checkBeacon`.
        } else if (!in_gate) {
            g.alarmed = false;
        } else if (!g.alarmed and lk.monoMs() >= alarm_again_ms) {
            g.alarmed = alarm(t, g.beside);
            // Lookout holds an alert for each ship of `gates`. It can refuse one more
            // when the ones that nobody answered are of ships that left.
            // This vessel has its alarm as soon as there is room again.
            if (!g.alarmed) alarm_again_ms = lk.monoMs() + 5_000;
            if (g.alarmed) g.held = true;
        }
        g.shown = in_gate or (g.shown and set.cpa_alarm and staysShown(sol, set));
        if (!g.held) g.entered = false else if (!isOld(t)) {
            if (range orelse if (sol) |s| s.range_m else null) |m| g.entered = g.entered or m < set.cpa_limit_m;
        }
        // The two passed each other, or they keep well clear, so this danger is over.
        // When the vessel turns and comes again, that is a new one, also when the
        // mariner answered the last one a moment ago: an alarm is raised one time,
        // so a raise that Lookout holds to that answer is never heard. An old report
        // does not say that it is over, and neither does a missing position.
        const past = !in_gate and !isOld(t) and
            if (sol) |s| s.passed(set.cpa_limit_m) or !staysNear(s, set) else range != null;
        if (g.over.holds(g.held and past, lk.monoMs())) {
            var key: [max_key]u8 = undefined;
            var who: [max_name]u8 = undefined;
            var body: [200]u8 = undefined;
            const came = if (g.entered) std.fmt.bufPrint(&body, "{s} came inside your CPA limit", .{whoIs(&who, t)}) catch "" else "";
            _ = lk.clearAlertSaying(alertKey(&key, "cpa", t.mmsi), came);
            g.held = false;
            g.over = .{};
        }
    }
    place(set);
    if (!Targets.isOpen()) return;
    // The row carries the solution the triangle is coloured by, so the table and
    // the chart cannot disagree about which vessel is dangerous.
    for (inputs.traffic.targets()) |*t| {
        const g = gateOf(t.mmsi) orelse continue;
        if (!g.placed) continue;
        if (t.aton) targets.aid(t, t.at.?, here, isOld(t)) else targets.vessel(t, t.at.?, here, g.sol, passOf(t, g.sol), g.in_gate, isOld(t));
    }
}

/// Give the places on the chart and in the dialog. Lookout sends the nearest first, and
/// one with an alarm goes before all of them.
fn place(set: cfg.Tuned) void {
    var free: usize = max_shown;
    left_out = 0;
    for ([_]bool{ true, false }) |urgent| for (inputs.traffic.targets()) |*t| {
        const g = gateOf(t.mmsi) orelse continue;
        if (urgent) g.placed = false;
        const first = g.in_gate or g.held or g.warned or distress.kind(t.mmsi) != null;
        if (first != urgent or !visible(t, g, set)) continue;
        if (free == 0) {
            left_out += 1;
            continue;
        }
        free -= 1;
        g.placed = true;
    };
}

/// A beacon of somebody in need sounds with its first signal, and not when it comes
/// near: a person falls into the water, and the boat sails on, so the two are past
/// their nearest point from the first second. It can call before it knows its own
/// place, and then it sounds too. It sounds one time, until nobody hears it for so
/// long that it goes from the chart. A beacon that somebody only tests is silent.
fn checkBeacon(t: *const lk.Target, g: *Gate) void {
    if (t.age_ms > limitsOf(t).gone_ms) {
        g.alarmed = false;
        return;
    }
    if (t.under_test orelse false) return;
    const lost = t.at == null;
    if (g.alarmed and g.lost == lost) return;
    if (!g.alarmed and lk.monoMs() < beacon_again_ms) return;
    // An answer to an older call of this beacon must not silence a new one. A place
    // that comes later is the same call, so only the words change.
    if (distressAlarm(t, !g.alarmed)) {
        g.alarmed = true;
        g.lost = lost;
    } else if (!g.alarmed) beacon_again_ms = lk.monoMs() + 5_000;
}

/// One aid to navigation's own ruling: a warning the first time it says it has
/// drifted, re-armed when it reports itself back on station.
fn checkAid(t: *const lk.Target, g: *Gate) void {
    if (aton.wantsWarning(t.virtual_aton, t.off_position, g.warned)) {
        g.warned = true;
        offPositionWarning(t);
    } else if (g.warned and aton.rearm(t.off_position)) {
        g.warned = false;
        var key: [max_key]u8 = undefined;
        _ = lk.clearAlert(alertKey(&key, "aton", t.mmsi));
    }
}

/// True when a target has a position and was heard recently enough. Each such
/// ship goes through the gate, also one that the chart does not show.
fn known(t: *const lk.Target) bool {
    return t.at != null and t.age_ms <= limitsOf(t).gone_ms;
}

/// True when a target belongs on the chart and in the table. The speed limit is
/// for a calm picture. It never hides a ship that has an alarm.
fn visible(t: *const lk.Target, g: *const Gate, set: cfg.Tuned) bool {
    return known(t) and (g.shown or !set.hidden(t.mmsi, t.sog_mps, t.aton));
}

/// True while a hidden ship that had an alarm must still show. The limits are a
/// quarter wider than those of the alarm, so the ship does not come and go at
/// their edge. A ship that is past its nearest point is still near for a while, so
/// the distance counts too. With no own position nobody knows, and it stays.
fn staysShown(sol: ?cpa.Solution, set: cfg.Tuned) bool {
    return staysNear(sol orelse return true, set);
}

/// True while the ship is inside limits that are a quarter wider than those of the
/// alarm, by its distance or by its nearest point.
fn staysNear(s: cpa.Solution, set: cfg.Tuned) bool {
    const wide = set.cpa_limit_m * 1.25;
    return s.range_m < wide or s.dangerous(wide, set.tcpa_limit_s * 1.25);
}

/// True when nobody heard this target for so long that the mariner must see it.
fn isOld(t: *const lk.Target) bool {
    return t.age_ms > limitsOf(t).old_ms;
}

// ---- the scene ----------------------------------------------------------------

pub fn draw(c: *lk.Chart) void {
    const set = cfg.Tuned.now();
    const own = ownShip();
    const silent = silence();

    var drawn: usize = 0;
    var danger: usize = 0;
    var hidden: usize = 0;
    for (inputs.traffic.targets()) |*t| {
        const g = gateOf(t.mmsi) orelse continue;
        if (!visible(t, g, set)) {
            if (known(t)) hidden += 1;
            continue;
        }
        if (!g.placed) continue;
        const at = t.at.?;

        if (t.aton) {
            drawAid(c, t, at);
        } else {
            drawVessel(c, t, at, g, set);
            if (g.in_gate) danger += 1;
        }
        drawn += 1;
    }

    // Silence a mariner chose has to look different from silence that is
    // broken, so the line says "alarms off" while the switch is off. No own
    // position outranks both: there is no CPA to be silent about.
    //
    // Silence that nobody chose comes before all of them: the picture is as it
    // was minutes ago, and the count of the targets says nothing about now.
    // Ships that are left out come next. A slow ship that the mariner hides is not
    // one of them.
    const heard = inputs.traffic.heard();
    const kept = heard - left_out;
    // The line counts the ships that the speed limit hides, as nobody sees on the
    // chart that something is left out.
    // The boat moves, and nobody knows where to. A mariner who trusts the alarm must
    // read that it cannot ring.
    const lost = own == null and inputs.boat.fresh() != null and set.cpa_alarm;
    var buf: [32]u8 = undefined;
    const rest = if (hidden > 0) std.fmt.bufPrint(&buf, ", {d} slow hidden", .{hidden}) catch "" else "";
    if (silent) |minutes|
        c.notice("No ships heard for {d} min", .{minutes})
    else if (left_out > 0)
        // On the chart, and not only in the settings: a ship that the mariner
        // sees from the boat and not here is the same silence.
        c.notice("Only {d} of {d} ships shown{s}{s}", .{
            kept,
            heard,
            rest,
            if (lost) ", no own course: no collision alarm" else if (own == null) ", no own position: no CPA" else if (!set.cpa_alarm) ", alarms off" else "",
        })
    else if (lost)
        c.notice("No own course: no collision alarm", .{})
    else if (own == null and inputs.boat.fresh() != null)
        c.degraded("{d} targets, no own course: no CPA{s}", .{ drawn, rest })
    else if (own == null)
        c.degraded("{d} targets, no own position: no CPA{s}", .{ drawn, rest })
    else if (set.cpa_alarm and inputs.sog.fresh() == null)
        c.degraded("{d} targets, {d} in CPA alarm, no own speed: we count as at rest{s}", .{ drawn, danger, rest })
    else if (set.cpa_alarm)
        c.status("{d} targets, {d} in CPA alarm{s}", .{ drawn, danger, rest })
    else
        c.status("{d} targets, alarms off{s}", .{ drawn, rest });
}

/// When the youngest report of any target came, on the monotonic clock. Null
/// until the first one. The host drops a target after ten minutes, so the list
/// alone forgets that somebody was heard.
var heard_at_ms: ?i64 = null;

/// The minutes for which nobody was heard, when the chart must say so.
///
/// Each target counts, also one that is not drawn and an aid to navigation: a
/// report of any of them shows that the receiver works.
fn silence() ?i64 {
    const now = lk.monoMs();
    var all_old = true;
    for (inputs.traffic.targets()) |*t| {
        const at = now - t.age_ms;
        if (heard_at_ms == null or at > heard_at_ms.?) heard_at_ms = at;
        if (!isOld(t)) all_old = false;
    }
    const heard = heard_at_ms orelse return null;
    return age.quiet(now - heard, all_old);
}

/// One vessel: the triangle, its heading line and its speed vector, coloured
/// by the ruling already in its gate. An old one is an open triangle with a
/// cross and has no lines: nobody knows where it points or goes now. It stays
/// red when it was dangerous, as silence ends no danger.
fn drawVessel(
    c: *lk.Chart,
    t: *const lk.Target,
    at: lk.Point,
    g: *const Gate,
    set: cfg.Tuned,
) void {
    const sol = g.sol;
    const in_gate = g.in_gate;
    const color: lk.Color = if (in_gate) .target_danger else .target;
    var idb: [id_len]u8 = undefined;
    var pick: Pick = .{};
    pick.vessel(t, sol);
    const old = isOld(t);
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
    var pick: Pick = .{};
    pick.aid(t);
    c.symbol(
        objectId(&idb, t.mmsi, .symbol),
        if (isOld(t)) .aton_old else if (t.virtual_aton) .aton_virtual else .aton,
        at,
        .{
            // An aid that has drifted off its charted position is a hazard in
            // the wrong place: it takes the warning colour.
            .color = if (t.off_position orelse false) .warning else .target,
            .pick = .{ .title = pick.title(t), .rows = pick.rows() },
        },
    );
}

/// Own ship as cpa.zig wants it, or null when there is no usable fix, or no course
/// while the boat moves.
///
/// A missing or stale speed reads as stopped rather than disabling the CPA:
/// the traffic's own motion is most of the closing rate, and a target bearing
/// down on a boat whose log has failed is still worth an alarm.
fn ownShip() ?cpa.State {
    const at = inputs.boat.fresh() orelse return null;
    return .from(at.lat, at.lon, inputs.sog.fresh(), inputs.cog.fresh());
}

fn passOf(t: *const lk.Target, sol: ?cpa.Solution) cpa.Pass {
    return .of(sol, inputs.boat.fresh() != null, ownShip() != null, .from(0, 0, t.sog_mps, t.cog_deg orelse t.heading_deg));
}

// ---- the gate table -------------------------------------------------------

/// The ruling on this MMSI, or null when no evaluation has reached it. `draw`
/// reads this and never creates: the gate table is the decision path's.
fn gateOf(mmsi: u32) ?*Gate {
    const at = gate_at[placeOf(mmsi)];
    return if (at == 0) null else &gates[at - 1];
}

/// The place of this MMSI in `gate_at`, or the empty one where it goes.
fn placeOf(mmsi: u32) usize {
    var i: usize = ((mmsi *% 2654435761) >> 16) % gate_at.len;
    while (gate_at[i] != 0 and gates[gate_at[i] - 1].mmsi != mmsi) i = (i + 1) % gate_at.len;
    return i;
}

fn gateFor(mmsi: u32) ?*Gate {
    if (gateOf(mmsi)) |g| return g;
    if (n_gates == max_targets) {
        if (!table_full_logged) {
            table_full_logged = true;
            lk.log(.warn, "target table full at {d}; further targets have no alarm", .{max_targets});
        }
        return null;
    }
    const g = &gates[n_gates];
    n_gates += 1;
    g.* = .{ .mmsi = mmsi };
    gate_at[placeOf(mmsi)] = @intCast(n_gates);
    return g;
}

/// Drop the targets that are not `seen`. They have left the host's
/// snapshot, so nothing is latched for them any more; the last entry fills the
/// hole, because order carries no meaning here.
fn prune() void {
    var i: usize = 0;
    while (i < n_gates) {
        if (gates[i].seen) {
            i += 1;
        } else {
            n_gates -= 1;
            gates[i] = gates[n_gates];
        }
    }
    @memset(&gate_at, 0);
    for (gates[0..n_gates], 1..) |g, at| gate_at[placeOf(g.mmsi)] = @intCast(at);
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

/// What a hover over a target says. Fixed buffers, and it lives only as long as
/// the `c.symbol` call it is passed to: the library serializes the rows there
/// and then.
///
/// UNITS. These are display strings in knots, degrees, metres and minutes,
/// formatted here. That breaks the rule that units convert in the core. See
/// PROTOTYPE-CONCERNS.md.
const Pick = struct {
    /// Room for every row `vessel` and `aid` can add: MMSI, SOG, COG, HDG,
    /// CPA, TCPA, Age.
    buf: [7][40]u8 = undefined,
    store: [7][2][]const u8 = undefined,
    n: usize = 0,
    name_buf: [max_name]u8 = undefined,

    fn add(self: *Pick, key: []const u8, comptime fmt: []const u8, args: anytype) void {
        if (self.n == self.buf.len) return;
        const v = std.fmt.bufPrint(&self.buf[self.n], fmt, args) catch return;
        self.store[self.n] = .{ key, v };
        self.n += 1;
    }

    fn vessel(self: *Pick, t: *const lk.Target, sol: ?cpa.Solution) void {
        self.add("MMSI", "{d}", .{t.mmsi});
        if (t.sog_mps) |s| self.add("SOG", "{d:.1} kn", .{lk.knots(s)});
        if (t.cog_deg) |c| self.add("COG", "{d:.0}\u{00b0}", .{c});
        if (t.heading_deg) |h| self.add("HDG", "{d:.0}\u{00b0}", .{h});
        // CPA and TCPA only when own ship's fix allowed the solve, and only
        // while the target is still closing.
        if (sol) |s| {
            if (s.tcpa_s) |tc| {
                if (tc >= 0) {
                    self.add("CPA", "{d:.0} m", .{s.cpa_m});
                    self.add("TCPA", "{d:.1} min", .{tc / 60.0});
                }
            }
        }
        if (t.mmsi >= 10_000_000) switch (passOf(t, sol)) {
            .ahead => {},
            .away => self.add("CPA", "moves away", .{}),
            .steady => self.add("CPA", "keeps its distance", .{}),
            .no_course => self.add("CPA", "unknown, as it sends no course", .{}),
            .no_place => self.add("CPA", "unknown, as your boat has no position", .{}),
            .no_own_course => self.add("CPA", "unknown, as your boat has no course", .{}),
        };
        self.add("Age", "{d} s", .{@divTrunc(t.age_ms, 1000)});
    }

    fn aid(self: *Pick, t: *const lk.Target) void {
        self.add("MMSI", "{d}", .{t.mmsi});
        self.add("Type", "{s}", .{aton.navaidName(t.aton_type)});
        self.add("Virtual", "{s}", .{if (t.virtual_aton) "yes" else "no"});
        if (t.off_position) |off| self.add("Off position", "{s}", .{if (off) "YES" else "no"});
        self.add("Age", "{d} s", .{@divTrunc(t.age_ms, 1000)});
    }

    /// The name the target reports, or its MMSI.
    fn title(self: *Pick, t: *const lk.Target) []const u8 {
        if (distress.called(t.mmsi, t.under_test)) |what| return what;
        if (t.name().len > 0) return t.name();
        if (t.aton) return std.fmt.bufPrint(&self.name_buf, "AtoN {d}", .{t.mmsi}) catch "Aid to navigation";
        return std.fmt.bufPrint(&self.name_buf, "MMSI {d}", .{t.mmsi}) catch "AIS target";
    }

    fn rows(self: *Pick) []const [2][]const u8 {
        return self.store[0..self.n];
    }
};

/// The name to put in an alert, or the MMSI when the target has not sent one.
fn whoIs(buf: *[max_name]u8, t: *const lk.Target) []const u8 {
    if (distress.called(t.mmsi, t.under_test)) |what| return what;
    if (t.name().len > 0) return t.name();
    return std.fmt.bufPrint(buf, "{d}", .{t.mmsi}) catch "unknown";
}

/// The key the host holds one alert under: the condition, then the MMSI. The
/// prefix keeps the two conditions in key spaces of their own, so an aid's
/// warning and a vessel's alarm can never be read as one alert.
fn alertKey(buf: *[max_key]u8, comptime what: []const u8, mmsi: u32) []const u8 {
    return std.fmt.bufPrint(buf, what ++ ":{d}", .{mmsi}) catch buf[0..0];
}

/// One warning for an aid to navigation that says it has left its charted
/// position. A warning, not an alarm: the buoy is in the wrong place, which is
/// a reason to distrust it, not a collision in the next ten minutes.
fn offPositionWarning(t: *const lk.Target) void {
    var who_buf: [max_name]u8 = undefined;
    var key_buf: [max_key]u8 = undefined;
    var body: [200]u8 = undefined;
    const text = std.fmt.bufPrint(&body, "{s} ({s}) reports itself off position", .{
        whoIs(&who_buf, t),
        aton.navaidName(t.aton_type),
    }) catch return;
    _ = lk.alertKeyed(alertKey(&key_buf, "aton", t.mmsi), .warning, "AtoN off position", text);
}

/// The alarm of a beacon that somebody in need switched on. No setting stops it: the
/// switch of the collision alarm is about ships. `new` is a call that Lookout has not
/// heard yet, so the alarm of an older one goes first.
///
/// False when Lookout refused it.
fn distressAlarm(t: *const lk.Target, new: bool) bool {
    var who_buf: [max_name]u8 = undefined;
    var key_buf: [max_key]u8 = undefined;
    var body: [200]u8 = undefined;
    const key = alertKey(&key_buf, "distress", t.mmsi);
    const text = std.fmt.bufPrint(&body, "{s} sends a distress signal{s}", .{
        whoIs(&who_buf, t),
        if (t.at == null) " and no position" else "",
    }) catch return true;
    if (new) _ = lk.clearAlert(key);
    return lk.alertKeyed(key, .alarm, "AIS distress signal", text) >= 0;
}

/// One alarm, on the edge into the gate.
///
/// The key is the vessel, so the same approach said again is the same alarm
/// and the mariner's acknowledgement holds. NO CPA OR TCPA IN THE BODY: both
/// move every second, and an alert whose words move is one the mariner cannot
/// silence. They are on the chart and in the targets dialog, which is where a
/// figure that moves belongs.
///
/// False when Lookout refused it.
fn alarm(t: *const lk.Target, beside: bool) bool {
    var who_buf: [max_name]u8 = undefined;
    var key_buf: [max_key]u8 = undefined;
    var body: [200]u8 = undefined;
    const text = std.fmt.bufPrint(&body, "{s} {s}", .{
        whoIs(&who_buf, t),
        if (beside) "is inside your CPA limit and sends no course" else "is closing inside your CPA limit",
    }) catch return true;
    return lk.alertKeyed(alertKey(&key_buf, "cpa", t.mmsi), .alarm, "AIS CPA alarm", text) >= 0;
}
