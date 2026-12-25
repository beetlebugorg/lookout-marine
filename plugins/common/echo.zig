//! Is a ship with our own MMSI the echo of our transponder, or a real ship?
//!
//! A second receiver on the boat hears our own transponder and sends it as any
//! other ship. That ship is on top of us and rings the collision alarm. But two
//! boats can have one MMSI: a tender with the number of its yacht, or a
//! transponder that was bought used. Such a ship is real and must stay, most of
//! all when it comes near.
//!
//! An echo is a report of our own, so it stands at a place where our boat was.
//! A message with our number is hidden when its place is within `near_m` of a
//! place that the boat had in the last `age_ms`. Each other one is a ship, and
//! is drawn and can ring as every ship. With no place of our own for a minute
//! nothing says that it is an echo, and it is a ship: a ghost is better than a
//! hole.
//!
//! Pure state, no host imports: `zig build test` runs the tests natively.

const std = @import("std");

/// An echo is nearer than this to a place of our own. The echo is the same
/// report, so the two are equal when the receiver gives out each one. Some
/// give out one now and then, and the boat went on between them.
pub const near_m: f64 = 50;

/// How long a place of our own counts.
pub const age_ms: i64 = 60_000;

/// One place is kept for each second, so the track has the whole minute.
const spacing_ms: i64 = 1_000;
const slots = 64;

const m_per_deg: f64 = 6_371_000.0 * std.math.pi / 180.0;

const Fix = struct { lat: f64, lon: f64, at_ms: i64 };

pub const Echo = struct {
    track: [slots]Fix = undefined,
    /// The slot of the next place, and how many are filled.
    next: usize = 0,
    len: usize = 0,
    /// The last message with our number that had a place was an echo.
    last_hidden: bool = false,

    /// Our boat is here now.
    pub fn here(self: *Echo, lat: f64, lon: f64, now_ms: i64) void {
        if (self.len > 0) {
            const last = &self.track[(self.next + slots - 1) % slots];
            // The newest place of this second stands for it.
            if (now_ms - last.at_ms < spacing_ms and now_ms >= last.at_ms) {
                last.lat = lat;
                last.lon = lon;
                return;
            }
        }
        self.track[self.next] = .{ .lat = lat, .lon = lon, .at_ms = now_ms };
        self.next = (self.next + 1) % slots;
        self.len = @min(self.len + 1, slots);
    }

    /// True when a message with our number is our own transponder, and the
    /// caller drops it. `lat` and `lon` are the place in the message. A message
    /// with no place, such as the name of the ship, goes with the last one that
    /// had a place.
    pub fn hides(self: *Echo, lat: ?f64, lon: ?f64, now_ms: i64) bool {
        if (lat == null or lon == null) return self.last_hidden;
        self.last_hidden = false;
        for (self.track[0..self.len]) |f| {
            if (now_ms - f.at_ms > age_ms or f.at_ms > now_ms) continue;
            if (meters(f.lat, f.lon, lat.?, lon.?) <= near_m) {
                self.last_hidden = true;
                break;
            }
        }
        return self.last_hidden;
    }
};

/// The distance of two places that are near each other, on a plane.
fn meters(lat1: f64, lon1: f64, lat2: f64, lon2: f64) f64 {
    var dlon = lon2 - lon1;
    if (dlon > 180) dlon -= 360;
    if (dlon < -180) dlon += 360;
    const x = dlon * @cos(std.math.degreesToRadians((lat1 + lat2) / 2)) * m_per_deg;
    const y = (lat2 - lat1) * m_per_deg;
    return @sqrt(x * x + y * y);
}

/// The MMSI that a person wrote, or null when the text is not one. An MMSI has
/// nine digits. Blanks around it and between its groups do not count.
pub fn mmsiOf(text: []const u8) ?u32 {
    var n: u32 = 0;
    var digits: usize = 0;
    for (text) |c| switch (c) {
        ' ', '\t' => {},
        '0'...'9' => {
            if (digits == 9) return null;
            n = n * 10 + (c - '0');
            digits += 1;
        },
        else => return null,
    };
    return if (digits == 9 and n != 0) n else null;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

const t = std.testing;

/// Degrees of latitude for a number of meters.
fn north(m: f64) f64 {
    return m / m_per_deg;
}

/// A boat that goes north with 30 knots, one report each two seconds.
fn underWay(e: *Echo, from_ms: i64, to_ms: i64) void {
    var ms = from_ms;
    while (ms <= to_ms) : (ms += 2_000) e.here(38.0 + north(15.4 * @as(f64, @floatFromInt(ms)) / 1000.0), -76.0, ms);
}

test "our transponder, heard again some seconds late at 30 knots, is hidden" {
    var e = Echo{};
    underWay(&e, 0, 20_000);
    // The report of second 14, which comes at second 20: 92 m behind the boat.
    try t.expect(e.hides(38.0 + north(15.4 * 14), -76.0, 20_000));
    // And a place between two reports, as a receiver that rounds gives it.
    try t.expect(e.hides(38.0 + north(15.4 * 15), -76.0, 20_000));
}

test "a tender with our number, 100 m off and coming nearer, is a ship" {
    var e = Echo{};
    underWay(&e, 0, 20_000);
    const boat = 38.0 + north(15.4 * 20);
    // Abeam, to the east: 100 m, 80 m, and 60 m.
    for ([_]f64{ 100, 80, 60 }) |m| {
        const east = m / (m_per_deg * @cos(std.math.degreesToRadians(boat)));
        try t.expect(!e.hides(boat, -76.0 + east, 20_000));
    }
}

test "the same tender on its davits is hidden, also when the boat moves" {
    var e = Echo{};
    underWay(&e, 0, 20_000);
    // Ten meters aft of the antenna, at each report of its own.
    var ms: i64 = 2_000;
    while (ms <= 20_000) : (ms += 6_000) {
        const boat = 38.0 + north(15.4 * @as(f64, @floatFromInt(ms)) / 1000.0);
        try t.expect(e.hides(boat - north(10), -76.0, ms));
    }
}

test "with no place of our own for a minute, our number is a ship" {
    var e = Echo{};
    // Before the first place.
    try t.expect(!e.hides(38.0, -76.0, 0));
    e.here(38.0, -76.0, 0);
    try t.expect(e.hides(38.0, -76.0, 60_000));
    try t.expect(!e.hides(38.0, -76.0, 60_001));
}

test "a message with no place goes with the last one that had a place" {
    var e = Echo{};
    try t.expect(!e.hides(null, null, 0));
    e.here(38.0, -76.0, 0);
    try t.expect(e.hides(38.0, -76.0, 1_000));
    try t.expect(e.hides(null, null, 2_000));
    try t.expect(!e.hides(38.1, -76.0, 3_000));
    try t.expect(!e.hides(null, null, 4_000));
}

test "the track keeps a minute, with ten places in each second" {
    var e = Echo{};
    var ms: i64 = 0;
    while (ms <= 90_000) : (ms += 100) e.here(38.0 + north(15.4 * @as(f64, @floatFromInt(ms)) / 1000.0), -76.0, ms);
    // The place of 59 s ago is there, and the one of 80 s ago is not.
    try t.expect(e.hides(38.0 + north(15.4 * 31), -76.0, 90_000));
    try t.expect(!e.hides(38.0 + north(15.4 * 10), -76.0, 90_000));
}

test "two places on both sides of the date line are near" {
    var e = Echo{};
    e.here(10.0, 179.9999, 0);
    try t.expect(e.hides(10.0, -179.9999, 0));
}

test "an MMSI has nine digits" {
    try t.expectEqual(@as(?u32, 366999712), mmsiOf("366999712"));
    try t.expectEqual(@as(?u32, 366999712), mmsiOf(" 366 999 712 "));
    try t.expectEqual(@as(?u32, 1), mmsiOf("000000001"));
    try t.expectEqual(@as(?u32, null), mmsiOf(""));
    try t.expectEqual(@as(?u32, null), mmsiOf("36699971"));
    try t.expectEqual(@as(?u32, null), mmsiOf("3669997120"));
    try t.expectEqual(@as(?u32, null), mmsiOf("36699971x"));
    try t.expectEqual(@as(?u32, null), mmsiOf("000000000"));
}
