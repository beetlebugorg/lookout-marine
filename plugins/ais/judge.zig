//! The ruling of the collision alarm: which ship comes too close, which one is old, and what
//! the mariner reads about it. It draws nothing. Its cases are in `ztk/test/app/alarm.test`.
//!
//! `Target` is one ship as the interface of the plugin gives it, and `Host` is Lookout:
//!
//!   monoMs() i64                           a clock that never jumps
//!   alert(key, Level, title, text, mmsi) bool   false when Lookout has no room for it
//!   over(key, text) void                   the reason of the alarm is over
//!   log(text) void

const std = @import("std");
const nav = @import("nav");
const cpa = @import("cpa.zig");
const aton = @import("aton.zig");
const age = @import("age.zig");
const distress = @import("distress.zig");

pub const Level = enum { alarm, warning };

const knot_mps: f64 = 1852.0 / 3600.0;

/// As many as Lookout keeps (`max_targets` in src/plugin/aisstore.zig). Each one is
/// judged: a limit here would hide a ship that comes behind boats that do not.
pub const max_targets: usize = 4096;

/// The most on the chart and in the lists. The ones with an alarm go first, and then the
/// nearest. The chart says how many are left out.
pub const max_shown: usize = 256;

/// The buffer that names a target with no reported name: "AtoN " or "MMSI " and up to ten
/// digits. A name that the target did report is used as it comes, 32 bytes at most.
const max_name = 34;

/// The buffer of the key of an alert: a condition and up to ten digits of MMSI.
const max_key = 24;

/// The boat, as far as somebody knows it now
pub const Own = struct {
    at: ?nav.Point = null,
    sog_mps: ?f64 = null,
    cog_deg: ?f64 = null,

    /// The boat as cpa.zig wants it, or null when there is no usable fix, or no course while
    /// the boat moves.
    ///
    /// A missing or stale speed reads as stopped rather than disabling the CPA: the traffic's
    /// own motion is most of the closing rate, and a target bearing down on a boat whose log
    /// has failed is still worth an alarm.
    pub fn state(o: Own) ?cpa.State {
        const at = o.at orelse return null;
        return .from(at.lat, at.lon, o.sog_mps, o.cog_deg);
    }
};

/// The settings in SI, and the one rule that reads more than one of them.
pub const Tuned = struct {
    /// The danger gate's closest-approach limit, metres.
    cpa_limit_m: f64 = 926,
    /// The danger gate's time limit, seconds.
    tcpa_limit_s: f64 = 600,
    /// False silences the alarm AND the danger colour.
    cpa_alarm: bool = true,
    /// How far ahead a target's speed vector reaches, seconds.
    vector_seconds: f64 = 6 * 60,
    /// Targets slower than this are not drawn at all. Zero shows everything.
    min_sog_mps: f64 = 0,

    /// True when a vessel this slow is to be left off the chart while it has no
    /// alarm. An aid to navigation never moves and is never hidden by this. A ship
    /// that has not sent its speed is not a slow one. A signal of distress drifts,
    /// and somebody waits there.
    pub fn hidden(self: Tuned, mmsi: u32, sog_mps: ?f64, aid: bool) bool {
        if (aid or distress.kind(mmsi) != null) return false;
        return (sog_mps orelse return false) < self.min_sog_mps;
    }
};

pub fn Judge(comptime Target: type, comptime Host: type) type {
    return struct {
        pub fn limitsOf(t: *const Target) age.Limits {
            return if (distress.kind(t.mmsi) != null) age.of_distress else age.limits(t.aton, t.sog_mps);
        }

        /// What this plugin decided about one MMSI, and what it remembers between
        /// decisions. Where the target is and how old its report is are the library's;
        /// what is here is this plugin's own ruling on it, which `draw` renders.
        pub const Gate = struct {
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

        /// Run every target against own ship and leave the ruling in its gate.
        ///
        /// This is where the alarm is raised. The gate's edge is what holds one
        /// approach to one alarm: the reports arrive faster than the chart is drawn,
        /// and a target that stays inside the gate is already accounted for.
        ///
        /// `all` has the nearest first when it has more than `max_shown`.
        pub fn evaluate(all: []const Target, boat: Own, set: Tuned) void {
            const own = boat.state();
            const here = boat.at;

            // The ones that left go first, so there is a gate for each target.
            for (gates[0..n_gates]) |*g| g.seen = false;
            for (all) |*t| if (gateOf(t.mmsi)) |g| {
                g.seen = true;
            };
            prune();
            for (all) |*t| {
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
                } else if (!g.alarmed and Host.monoMs() >= alarm_again_ms) {
                    g.alarmed = alarm(t, g.beside);
                    // Lookout holds an alert for each ship of `gates`. It can refuse one more
                    // when the ones that nobody answered are of ships that left.
                    // This vessel has its alarm as soon as there is room again.
                    if (!g.alarmed) alarm_again_ms = Host.monoMs() + 5_000;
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
                if (g.over.holds(g.held and past, Host.monoMs())) {
                    var key: [max_key]u8 = undefined;
                    var who: [max_name]u8 = undefined;
                    var body: [200]u8 = undefined;
                    const came = if (g.entered) std.fmt.bufPrint(&body, "{s} came inside your CPA limit", .{whoIs(&who, t)}) catch "" else "";
                    Host.over(alertKey(&key, "cpa", t.mmsi), came);
                    g.held = false;
                    g.over = .{};
                }
            }
            place(all, set);
        }

        /// Give the places on the chart and in the lists. One with an alarm goes before all
        /// others.
        fn place(all: []const Target, set: Tuned) void {
            var free: usize = max_shown;
            left_out = 0;
            for ([_]bool{ true, false }) |urgent| for (all) |*t| {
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
        fn checkBeacon(t: *const Target, g: *Gate) void {
            if (t.age_ms > limitsOf(t).gone_ms) {
                g.alarmed = false;
                return;
            }
            if (t.under_test orelse false) return;
            const lost = t.at == null;
            if (g.alarmed and g.lost == lost) return;
            if (!g.alarmed and Host.monoMs() < beacon_again_ms) return;
            // An answer to an older call of this beacon must not silence a new one. A place
            // that comes later is the same call, so only the words change.
            if (distressAlarm(t, !g.alarmed)) {
                g.alarmed = true;
                g.lost = lost;
            } else if (!g.alarmed) beacon_again_ms = Host.monoMs() + 5_000;
        }

        /// One aid to navigation's own ruling: a warning the first time it says it has
        /// drifted, re-armed when it reports itself back on station.
        fn checkAid(t: *const Target, g: *Gate) void {
            if (aton.wantsWarning(t.virtual_aton, t.off_position, g.warned)) {
                g.warned = true;
                offPositionWarning(t);
            } else if (g.warned and aton.rearm(t.off_position)) {
                g.warned = false;
                var key: [max_key]u8 = undefined;
                Host.over(alertKey(&key, "aton", t.mmsi), "");
            }
        }

        /// True when a target has a position and was heard recently enough. Each such
        /// ship goes through the gate, also one that the chart does not show.
        pub fn known(t: *const Target) bool {
            return t.at != null and t.age_ms <= limitsOf(t).gone_ms;
        }

        /// True when a target belongs on the chart and in the table. The speed limit is
        /// for a calm picture. It never hides a ship that has an alarm.
        pub fn visible(t: *const Target, g: *const Gate, set: Tuned) bool {
            return known(t) and (g.shown or !set.hidden(t.mmsi, t.sog_mps, t.aton));
        }

        /// True while a hidden ship that had an alarm must still show. The limits are a
        /// quarter wider than those of the alarm, so the ship does not come and go at
        /// their edge. A ship that is past its nearest point is still near for a while, so
        /// the distance counts too. With no own position nobody knows, and it stays.
        fn staysShown(sol: ?cpa.Solution, set: Tuned) bool {
            return staysNear(sol orelse return true, set);
        }

        /// True while the ship is inside limits that are a quarter wider than those of the
        /// alarm, by its distance or by its nearest point.
        fn staysNear(s: cpa.Solution, set: Tuned) bool {
            const wide = set.cpa_limit_m * 1.25;
            return s.range_m < wide or s.dangerous(wide, set.tcpa_limit_s * 1.25);
        }

        /// A ship passes. A coast station does not, and its number begins with 00 (ITU-R M.585).
        /// Nor does somebody in need: the boat goes there.
        pub fn passes(t: *const Target) bool {
            return !t.aton and t.mmsi >= 10_000_000 and distress.kind(t.mmsi) == null;
        }

        /// What the two do from now on, for a target that `passes`
        pub fn passOf(t: *const Target, g: *const Gate, boat: Own) cpa.Pass {
            return .of(g.sol, .{
                .place = boat.at != null,
                .own_course = boat.state() != null,
                .own_speed = boat.sog_mps != null,
                .course = cpa.State.from(0, 0, t.sog_mps, t.cog_deg orelse t.heading_deg) != null,
                .speed = t.sog_mps != null,
                .fresh = !isOld(t),
                .alarm = g.in_gate,
            });
        }

        /// The same in the two numbers of `ships-judge`: {METERS SECONDS}. A pass that is over
        /// has negative seconds, one that keeps its distance has none, and what nobody knows
        /// has neither.
        pub fn found(t: *const Target, g: *const Gate, boat: Own) [2]f64 {
            const none = std.math.nan(f64);
            const s = g.sol orelse return @splat(none);
            if (!passes(t)) return @splat(none);
            return switch (passOf(t, g, boat)) {
                .ahead, .away => .{ s.cpa_m, s.tcpa_s.? },
                .steady => .{ s.cpa_m, none },
                else => @splat(none),
            };
        }

        /// True when nobody heard this target for so long that the mariner must see it.
        pub fn isOld(t: *const Target) bool {
            return t.age_ms > limitsOf(t).old_ms;
        }

        // ---- what the chart says of all of them

        pub const State = enum { running, degraded, notice };
        pub const Report = struct { state: State, text: []const u8 };

        /// One line about the picture. Silence that a mariner chose has to look different from
        /// silence that is broken, so it says "collision alarm off" while the switch is off. No own
        /// position outranks both: there is no CPA to be silent about. A ship that had its alarm
        /// before keeps it, so the line then says that no new one can come.
        ///
        /// `heard` is how many ships Lookout has, and `all` the ones that came here. A `notice`
        /// stands on the chart, and not only on the page of the plugin.
        pub fn report(buf: []u8, all: []const Target, heard: usize, boat: Own, set: Tuned) Report {
            var drawn: usize = 0;
            var danger: usize = 0;
            var hidden: usize = 0;
            for (all) |*t| {
                const g = gateOf(t.mmsi) orelse continue;
                if (!visible(t, g, set)) {
                    if (known(t)) hidden += 1;
                    continue;
                }
                // The line is about ships. A beacon has an alarm of its own, or is in a test.
                if (!g.placed or t.aton or distress.kind(t.mmsi) != null) continue;
                if (g.in_gate) danger += 1;
                drawn += 1;
            }
            const own = boat.state();
            // The boat moves, and nobody knows where to. A mariner who trusts the alarm must read
            // that it cannot ring.
            const lost = own == null and boat.at != null and set.cpa_alarm;
            // The line counts the ships that the speed limit hides, as nobody sees on the chart
            // that something is left out.
            var room: [32]u8 = undefined;
            const rest = if (hidden > 0) std.fmt.bufPrint(&room, ", {d} slow hidden", .{hidden}) catch "" else "";
            const ships = if (drawn == 1) "ship" else "ships";
            const none = if (danger > 0) "No new collision alarm" else "No collision alarm";
            const lacks = if (boat.at != null) "course" else "position";
            // Silence that nobody chose comes before all: the picture is as it was minutes ago.
            if (silence(all)) |minutes| return say(buf, .notice, "No ships heard for {d} min", .{minutes});
            // Ships that are left out come next: one that the mariner sees from the boat and not
            // here is the same silence. A slow ship that the mariner hides is not one of them.
            const kept = all.len - left_out;
            if (heard > kept) {
                // The alarm comes first, as a phone cuts the end of the line.
                if (own == null) return say(buf, .notice, "{s}: your boat has no {s}. Only {d} of {d} ships shown{s}", .{ none, lacks, kept, heard, rest });
                return say(buf, .notice, "Only {d} of {d} ships shown{s}{s}", .{ kept, heard, rest, if (set.cpa_alarm) "" else ", collision alarm off" });
            }
            if (lost) return say(buf, .notice, "{s}: your boat has no course", .{none});
            if (own == null) return say(buf, .degraded, "{d} {s}{s}. {s}: your boat has no {s}", .{ drawn, ships, rest, none, lacks });
            if (!set.cpa_alarm) return say(buf, .running, "{d} {s}{s}, collision alarm off", .{ drawn, ships, rest });
            if (boat.sog_mps == null) return say(buf, .degraded, "{d} {s}, {d} with an alarm{s}. Your boat sends no speed, so it counts as lying still", .{ drawn, ships, danger, rest });
            return say(buf, .running, "{d} {s}, {d} with an alarm{s}", .{ drawn, ships, danger, rest });
        }

        fn say(buf: []u8, state: State, comptime fmt: []const u8, args: anytype) Report {
            return .{ .state = state, .text = std.fmt.bufPrint(buf, fmt, args) catch "" };
        }

        /// When the youngest report of any target came, on the monotonic clock. Null
        /// until the first one. The host drops a target after ten minutes, so the list
        /// alone forgets that somebody was heard.
        var heard_at_ms: ?i64 = null;

        /// The minutes for which nobody was heard, when the chart must say so.
        ///
        /// Each target counts, also one that is not drawn and an aid to navigation: a
        /// report of any of them shows that the receiver works.
        fn silence(all: []const Target) ?i64 {
            const now = Host.monoMs();
            var all_old = true;
            for (all) |*t| {
                const at = now - t.age_ms;
                if (heard_at_ms == null or at > heard_at_ms.?) heard_at_ms = at;
                if (!isOld(t)) all_old = false;
            }
            const heard = heard_at_ms orelse return null;
            return age.quiet(now - heard, all_old);
        }

        // ---- the gate table

        /// The ruling on this MMSI, or null when no evaluation has reached it. `draw`
        /// reads this and never creates: the gate table is the decision path's.
        pub fn gateOf(mmsi: u32) ?*Gate {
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
                    Host.log("target table full, further targets have no alarm");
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

        // ---- what the mariner reads

        /// What a hover over a target says. Fixed buffers, and it lives only as long as
        /// the `c.symbol` call it is passed to: the library serializes the rows there
        /// and then.
        ///
        /// UNITS. These are display strings in knots, degrees, metres and minutes,
        /// formatted here. That breaks the rule that units convert in the core. See
        /// PROTOTYPE-CONCERNS.md.
        pub const Pick = struct {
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

            pub fn vessel(self: *Pick, t: *const Target, g: *const Gate, boat: Own) void {
                self.add("MMSI", "{d}", .{t.mmsi});
                if (t.sog_mps) |s| self.add("SOG", "{d:.1} kn", .{nav.knots(s)});
                if (t.cog_deg) |c| self.add("COG", "{d:.0}\u{00b0}", .{c});
                if (t.heading_deg) |h| self.add("HDG", "{d:.0}\u{00b0}", .{h});
                // How close it passes and when, or why nobody knows
                if (passes(t)) {
                    const pass = passOf(t, g, boat);
                    if (pass.why()) |why| {
                        self.add("CPA", "{s}", .{why});
                    } else if (g.sol) |s| {
                        self.add("CPA", "{d:.0} m", .{s.cpa_m});
                        self.add("TCPA", "{d:.1} min", .{s.tcpa_s.? / 60.0});
                    }
                }
                self.add("Age", "{d} s", .{@divTrunc(t.age_ms, 1000)});
            }

            pub fn aid(self: *Pick, t: *const Target) void {
                self.add("MMSI", "{d}", .{t.mmsi});
                self.add("Type", "{s}", .{aton.navaidName(t.aton_type)});
                self.add("Virtual", "{s}", .{if (t.virtual_aton) "yes" else "no"});
                if (t.off_position) |off| self.add("Off position", "{s}", .{if (off) "YES" else "no"});
                self.add("Age", "{d} s", .{@divTrunc(t.age_ms, 1000)});
            }

            /// The name the target reports, or its MMSI.
            pub fn title(self: *Pick, t: *const Target) []const u8 {
                if (distress.called(t.mmsi, t.under_test)) |what| return what;
                if (t.name().len > 0) return t.name();
                if (t.aton) return std.fmt.bufPrint(&self.name_buf, "AtoN {d}", .{t.mmsi}) catch "Aid to navigation";
                return std.fmt.bufPrint(&self.name_buf, "MMSI {d}", .{t.mmsi}) catch "AIS target";
            }

            pub fn rows(self: *Pick) []const [2][]const u8 {
                return self.store[0..self.n];
            }
        };

        /// The name to put in an alert, or the MMSI when the target has not sent one.
        fn whoIs(buf: *[max_name]u8, t: *const Target) []const u8 {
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
        fn offPositionWarning(t: *const Target) void {
            var who_buf: [max_name]u8 = undefined;
            var key_buf: [max_key]u8 = undefined;
            var body: [200]u8 = undefined;
            const text = std.fmt.bufPrint(&body, "{s} ({s}) reports itself off position", .{
                whoIs(&who_buf, t),
                aton.navaidName(t.aton_type),
            }) catch return;
            _ = Host.alert(alertKey(&key_buf, "aton", t.mmsi), .warning, "AtoN off position", text, t.mmsi);
        }

        /// The alarm of a beacon that somebody in need switched on. No setting stops it: the
        /// switch of the collision alarm is about ships. `new` is a call that Lookout has not
        /// heard yet, so the alarm of an older one goes first.
        ///
        /// False when Lookout refused it.
        fn distressAlarm(t: *const Target, new: bool) bool {
            var who_buf: [max_name]u8 = undefined;
            var key_buf: [max_key]u8 = undefined;
            var body: [200]u8 = undefined;
            const key = alertKey(&key_buf, "distress", t.mmsi);
            const text = std.fmt.bufPrint(&body, "{s} sends a distress signal{s}", .{
                whoIs(&who_buf, t),
                if (t.at == null) " and no position" else "",
            }) catch return true;
            if (new) Host.over(key, "");
            return Host.alert(key, .alarm, "AIS distress signal", text, t.mmsi);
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
        fn alarm(t: *const Target, beside: bool) bool {
            var who_buf: [max_name]u8 = undefined;
            var key_buf: [max_key]u8 = undefined;
            var body: [200]u8 = undefined;
            const text = std.fmt.bufPrint(&body, "{s} {s}", .{
                whoIs(&who_buf, t),
                if (beside) "is inside your CPA limit and sends no course" else "is closing inside your CPA limit",
            }) catch return true;
            return Host.alert(alertKey(&key_buf, "cpa", t.mmsi), .alarm, "AIS CPA alarm", text, t.mmsi);
        }
    };
}
