//! What the plugins of the boat share: places, headings, and which source holds a value.
//! It reaches no host, so it also runs in a test.

const std = @import("std");
const hold = @import("hold.zig");
const compass = @import("compass.zig");
const echo = @import("echo.zig");

/// Which source behind one connection holds each value. See hold.zig.
pub const Hold = hold.Hold;
pub const sourceId = hold.idOf;
pub const SourceId = hold.Id;
pub const SourceKind = hold.Kind;

/// A true heading out of a magnetic one. See compass.zig.
pub const Variation = compass.Variation;
pub const trueHeading = compass.trueHeading;
/// Tells the echo of our own transponder from a real ship with our MMSI. See echo.zig.
pub const Echo = echo.Echo;
pub const mmsiOf = echo.mmsiOf;

/// Metres in a nautical mile.
pub const nm_m: f64 = 1852.0;

/// A distance in metres from a distance in nautical miles.
pub fn nm(n: f64) f64 {
    return n * nm_m;
}

/// Knots from metres per second. Everything crossing the API is SI; this is
/// for text a mariner reads.
pub fn knots(mps: f64) f64 {
    return mps * 1.9438444924406046;
}

pub const earth_radius_m: f64 = 6371008.8;

// ---------------------------------------------------------------------------
// Places
// ---------------------------------------------------------------------------

/// A place on the earth. Latitude first, always: the overlay wire format puts
/// longitude first and this type is what keeps that out of plugin code.
pub const Point = struct {
    lat: f64,
    lon: f64,

    /// Where you get to on `bearing_deg` true after `dist_m`. A sphere, not
    /// the ellipsoid the chart is drawn on: the error over 1 nm is under 4 m.
    pub fn destination(self: Point, bearing_deg: f64, dist_m: f64) Point {
        const lat1 = std.math.degreesToRadians(self.lat);
        const lon1 = std.math.degreesToRadians(self.lon);
        const brg = std.math.degreesToRadians(normalizeDeg(bearing_deg));
        const d = dist_m / earth_radius_m;

        const sin_lat1 = @sin(lat1);
        const cos_lat1 = @cos(lat1);
        const sin_d = @sin(d);
        const cos_d = @cos(d);

        const sin_lat2 = std.math.clamp(sin_lat1 * cos_d + cos_lat1 * sin_d * @cos(brg), -1.0, 1.0);
        const lat2 = std.math.asin(sin_lat2);
        const lon2 = lon1 + std.math.atan2(
            @sin(brg) * sin_d * cos_lat1,
            cos_d - sin_lat1 * sin_lat2,
        );
        return .{
            .lat = std.math.radiansToDegrees(lat2),
            // Folded, so a leg across the antimeridian does not post a
            // longitude the host would refuse.
            .lon = wrapLon(std.math.radiansToDegrees(lon2)),
        };
    }

    /// The initial great-circle bearing to `other`, degrees true.
    pub fn bearingTo(self: Point, other: Point) f64 {
        const lat1 = std.math.degreesToRadians(self.lat);
        const lat2 = std.math.degreesToRadians(other.lat);
        const dlon = std.math.degreesToRadians(wrapLon(other.lon - self.lon));
        const y = @sin(dlon) * @cos(lat2);
        const x = @cos(lat1) * @sin(lat2) - @sin(lat1) * @cos(lat2) * @cos(dlon);
        return normalizeDeg(std.math.radiansToDegrees(std.math.atan2(y, x)));
    }

    /// Metres to `other`, over the same sphere.
    pub fn distanceTo(self: Point, other: Point) f64 {
        const lat1 = std.math.degreesToRadians(self.lat);
        const lat2 = std.math.degreesToRadians(other.lat);
        const dlat = lat2 - lat1;
        const dlon = std.math.degreesToRadians(wrapLon(other.lon - self.lon));
        const s1 = @sin(dlat / 2);
        const s2 = @sin(dlon / 2);
        const h = s1 * s1 + @cos(lat1) * @cos(lat2) * s2 * s2;
        return 2 * earth_radius_m * std.math.asin(@sqrt(std.math.clamp(h, 0.0, 1.0)));
    }

    /// False for a position off the earth or carrying a NaN. The library
    /// refuses one before it records it.
    pub fn valid(self: Point) bool {
        return std.math.isFinite(self.lat) and std.math.isFinite(self.lon) and
            @abs(self.lat) <= 90.0 and @abs(self.lon) <= 180.0;
    }
};

/// A bearing folded into 0..360.
pub fn normalizeDeg(deg: f64) f64 {
    if (!std.math.isFinite(deg)) return 0;
    const r = @mod(deg, 360.0);
    return if (r < 0) r + 360.0 else r;
}

/// A longitude folded into -180..180.
pub fn wrapLon(deg: f64) f64 {
    if (!std.math.isFinite(deg)) return 0;
    return @mod(deg + 180.0, 360.0) - 180.0;
}
