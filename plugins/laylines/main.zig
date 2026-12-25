//! Laylines: the two tracks out of own ship's position for the leg that the boat
//! sails, one on each tack, drawn 1 nm long from the true wind direction. A boat
//! that points to windward gets the pair of the beat, and one that runs before the
//! wind the pair of the run.
//!
//! Wind or position that is missing, cleared, or older than the 5 s window
//! takes both lines off the chart and puts the plugin in `degraded`, because
//! a layline from a wind value half a minute old is a confident drawing of a
//! guess. The library owns that gate, the 1 Hz redraw and the status line;
//! this file owns the two bearings and what the lines look like.

const lk = @import("lk2");
const cfg = @import("config.zig");
const geo = @import("geo.zig");

comptime {
    lk.plugin(@This());
}

pub const Settings = cfg.groups;

pub const inputs = struct {
    pub const boat = lk.subscribePosition("navigation.position", .{});
    pub const twd = lk.subscribeNumber("environment.wind.directionTrue", .{ .label = "wind" });
    /// Which leg the boat sails, the beat or the run
    pub const heading = lk.subscribeNumber("navigation.headingTrue", .{ .optional = true });
    pub const course = lk.subscribeNumber("navigation.courseOverGroundTrue", .{ .optional = true });
    pub const speed = lk.subscribeNumber("navigation.speedOverGround", .{ .optional = true });
};

/// Solid, as the other lines that a plugin computes: a dashed line is a thing of
/// the chart. The tack owns the color.
const port_style = lk.Chart.Line{ .color = .layline_port, .width_pt = 1.5 };
const stbd_style = lk.Chart.Line{ .color = .layline_stbd, .width_pt = 1.5 };

/// Below this speed the course over ground is the noise of the GPS and says no
/// leg. It is 1 knot, as for the hull of the boat.
const course_mps: f64 = 1852.0 / 3600.0;

var sails: geo.Leg = .{};

/// How far the true wind must shift before the status line says a new number.
/// Only stops a 1 Hz status from filling the host log.
const status_step_deg: f64 = 5.0;

pub fn draw(c: *lk.Chart) void {
    const set = lk.settings(cfg.Angles);
    const from = inputs.boat.get();
    const twd = geo.normalizeDeg(inputs.twd.get());

    // Where the bow points, or where the boat goes when it has no compass.
    const course = if ((inputs.speed.fresh() orelse 0) >= course_mps) inputs.course.fresh() else null;
    const beat = sails.update(twd, inputs.heading.fresh() orelse course);
    const angle = if (beat) set.upwind_deg else set.downwind_deg;
    const port = geo.portBearingDeg(twd, angle);
    const stbd = geo.stbdBearingDeg(twd, angle);

    leg(c, "layline_port", from, port, port_style);
    leg(c, "layline_stbd", from, stbd, stbd_style);

    c.status("TWD {d:.0} deg, {s} {d:.0}/{d:.0}", .{
        @round(twd / status_step_deg) * status_step_deg,
        if (beat) "upwind" else "downwind",
        port,
        stbd,
    });
}

/// One line, from the boat along `bearing_deg`.
fn leg(c: *lk.Chart, id: []const u8, from: lk.Point, bearing_deg: f64, style: lk.Chart.Line) void {
    c.line(id, &.{ from, from.destination(bearing_deg, geo.layline_length_m) }, style);
}
