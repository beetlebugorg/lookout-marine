//! The AIS targets table: one row per target the chart is drawing.
//!
//! The declaration is the whole contract. The shell builds the dialog from it,
//! opens it from the menu it names, sorts any column, and formats every value
//! for the mariner. This file sends SI and nothing else: metres, metres per
//! second, degrees true, seconds.
//!
//! THE ORDERING POLICY IS THIS PLUGIN'S. A target inside the danger gate rides
//! in band 0 and everything else in band 1, and the mariner's column sort
//! applies within a band and never across one. Sort by name and the alarmed
//! vessel is still the first line on the screen, which is the only place it
//! belongs.
//!
//! Rows are built only while the dialog is open (`Targets.isOpen`), so a boat
//! whose mariner never opens it pays nothing for it. `evaluate` in main.zig is
//! what calls in here: a row is data, and it is written on the deciding path
//! beside the ruling it reports.

const std = @import("std");
const lk = @import("lk2");
const cpa = @import("cpa.zig");
const aton = @import("aton.zig");
const distress = @import("distress.zig");

/// The MMSI, as text: it is an identifier, not a quantity, and nobody wants it
/// with a thousands separator or sorted as a number. A row has the id of the
/// target's symbol (`objectId` in main.zig), a `t` and the MMSI, so a shell can
/// open the symbol of a row by its id.
const max_mmsi_text = 11;

pub const Targets = lk.table(.{
    .key = "targets",
    .title = "AIS Targets",
    .menu = "Vessels",
    .columns = &.{
        .{ .key = "name", .label = "Ship", .type = .text },
        .{ .key = "mmsi", .label = "MMSI", .type = .text },
        .{ .key = "range", .label = "Range", .type = .distance },
        .{ .key = "brg", .label = "Bearing", .type = .bearing },
        .{ .key = "sog", .label = "SOG", .type = .speed },
        .{ .key = "cpa", .label = "CPA", .type = .distance },
        .{ .key = "tcpa", .label = "TCPA", .type = .duration },
        // Why a row has a pass or none, by the words of cpa.Pass
        .{ .key = "pass", .label = "Pass", .type = .text },
        .{ .key = "state", .label = "", .type = .flag },
        // The time since the last report, for a target that has gone silent. The state
        // cannot say it: silence ends no alarm, so an old alarm is still an alarm.
        .{ .key = "heard", .label = "Heard", .type = .duration },
    },
    // The mariner opens this dialog to find out what is closing on the boat.
    .sort = .{ .key = "cpa", .ascending = true },
    .at = .{ .lat = "lat", .lon = "lon" },
});

/// A ship passes. A coast station does not, and its number begins with 00 (ITU-R M.585).
/// Nor does somebody in need: the boat goes there.
pub fn passes(mmsi: u32) bool {
    return mmsi >= 10_000_000 and distress.kind(mmsi) == null;
}

/// One vessel. `sol` is null when own ship's fix would not allow a CPA, and
/// then both approach columns are dashes rather than zeroes: never solved and
/// solved as zero are different values.
pub fn vessel(
    t: *const lk.Target,
    at: lk.Point,
    own: ?lk.Point,
    sol: ?cpa.Solution,
    pass: cpa.Pass,
    in_gate: bool,
    old: bool,
) void {
    var id_buf: [max_mmsi_text]u8 = undefined;
    const id = std.fmt.bufPrint(&id_buf, "t{d}", .{t.mmsi}) catch return;

    // Only a pass that is ahead has numbers worth reading. One that is over is history,
    // not a warning.
    const s: ?cpa.Solution = if (!passes(t.mmsi) or pass != .ahead) null else sol;
    const cpa_m: ?f64 = if (s) |x| x.cpa_m else null;
    const tcpa_s: ?f64 = if (s) |x| x.tcpa_s else null;

    // The danger zone is about ships. A beacon calls for help near and far, and in a test
    // it calls for none.
    const alarm = if (distress.kind(t.mmsi) != null) !(t.under_test orelse false) else in_gate;

    Targets.upsert(.{
        .id = id,
        // The one ruling the shell may not overturn: an alarmed target holds
        // the top of the table whatever column the mariner sorted by.
        // So does somebody in need.
        .band = @as(i32, if (in_gate or distress.kind(t.mmsi) != null) 0 else 1),
        .name = if (distress.called(t.mmsi, t.under_test)) |what| what else if (t.name().len > 0) t.name() else null,
        .mmsi = id[1..],
        .range = rangeTo(own, at),
        .brg = bearingTo(own, at),
        .sog = t.sog_mps,
        .cpa = cpa_m,
        .tcpa = tcpa_s,
        .pass = if (passes(t.mmsi)) pass.word() else null,
        .state = @as(?[]const u8, if (alarm) "alarm" else if (old) "old" else null),
        .heard = heard(t, old),
        .lat = at.lat,
        .lon = at.lon,
    });
}

/// One aid to navigation. It is in the set the chart draws, so it is in the
/// table; it is not going anywhere, so its speed and its approach are dashes.
pub fn aid(t: *const lk.Target, at: lk.Point, own: ?lk.Point, old: bool) void {
    var id_buf: [max_mmsi_text]u8 = undefined;
    const id = std.fmt.bufPrint(&id_buf, "t{d}", .{t.mmsi}) catch return;

    Targets.upsert(.{
        .id = id,
        .band = @as(i32, 1),
        .name = @as(?[]const u8, aton.navaidName(t.aton_type)),
        .mmsi = id[1..],
        .range = rangeTo(own, at),
        .brg = bearingTo(own, at),
        // An aid that says it has drifted is worth a coloured row: it is in
        // the wrong place, and the mariner is steering by it.
        .state = @as(?[]const u8, if (t.off_position orelse false) "warning" else if (old) "old" else null),
        .heard = heard(t, old),
        .lat = at.lat,
        .lon = at.lon,
    });
}

fn heard(t: *const lk.Target, old: bool) ?f64 {
    return if (old) @as(f64, @floatFromInt(@divFloor(t.age_ms, 1000))) else null;
}

fn rangeTo(own: ?lk.Point, at: lk.Point) ?f64 {
    return (own orelse return null).distanceTo(at);
}

fn bearingTo(own: ?lk.Point, at: lk.Point) ?f64 {
    return (own orelse return null).bearingTo(at);
}
