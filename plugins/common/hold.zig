//! Which source holds each value of the own ship, behind ONE connection.
//!
//! A gateway joins every instrument of the boat into one stream, so one row can
//! carry two receivers. The store knows the row and not the receivers in it, and
//! the last sentence would win: the boat jumps between two antennas, or thirty
//! miles when one receiver is wrong.
//!
//! The first source that sends a value holds it. Another one gets it after the
//! holder was silent for `silence_ms`, which is the time after which the store
//! calls a value old. A source that sends a better kind of the value does not
//! wait, and one that sends a lesser kind waits: a compass that knows true north
//! goes before a true heading that was made from a magnetic one.
//!
//! The table has one entry for each value and never grows. The time comes from
//! the caller, and nothing here reaches the host.

const std = @import("std");

/// How long the holder is silent before another source gets the value.
pub const silence_ms: i64 = 5_000;

/// A source, as a number: `$source` of Signal K, or the talker of NMEA 0183.
pub const Id = u64;

/// The number of a name. An empty name is a source as well: the one that does
/// not say who it is.
pub fn idOf(name: []const u8) Id {
    return std.hash.Wyhash.hash(0, name);
}

/// Where a value comes from. The order is the rank.
pub const Kind = enum {
    /// Made here from other values, or told by our own transponder, which has it
    /// from a GPS and says it late.
    derived,
    /// Sent by the instrument.
    sent,
};

/// One table for each connection. `Value` is the enum of the paths.
pub fn Hold(comptime Value: type) type {
    return struct {
        const Self = @This();

        const Holder = struct {
            id: Id,
            kind: Kind,
            at_ms: i64,
        };

        holders: std.EnumArray(Value, ?Holder) = .initFill(null),

        /// True when `id` may publish the value now, and then it holds it.
        /// `at_ms` is when the value was measured, on the clock of `now_ms`. An
        /// old value from the memory of a server holds nothing back.
        pub fn take(self: *Self, value: Value, id: Id, kind: Kind, at_ms: i64, now_ms: i64) bool {
            const slot = self.holders.getPtr(value);
            if (slot.*) |*h| {
                if (h.id == id and h.kind == kind) {
                    h.at_ms = @max(h.at_ms, at_ms);
                    return true;
                }
                const live = now_ms - h.at_ms < silence_ms;
                const better = @intFromEnum(kind) > @intFromEnum(h.kind) and now_ms - at_ms < silence_ms;
                if (live and !better) return false;
                // Two old values: the younger one says more.
                if (!live and at_ms <= h.at_ms) return false;
            }
            slot.* = .{ .id = id, .kind = kind, .at_ms = at_ms };
            return true;
        }

        /// The source says that it has no value. True when it was the holder:
        /// then the value is free, and the next source does not wait.
        pub fn drop(self: *Self, value: Value, id: Id, kind: Kind) bool {
            const slot = self.holders.getPtr(value);
            const h = slot.* orelse return false;
            if (h.id != id or h.kind != kind) return false;
            slot.* = null;
            return true;
        }
    };
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

const t = std.testing;
const Two = enum { position, heading };
const gp = idOf("GP");
const gn = idOf("GN");

test "the first source holds a value until it was silent for five seconds" {
    var h: Hold(Two) = .{};
    try t.expect(h.take(.position, gp, .sent, 0, 0));
    try t.expect(!h.take(.position, gn, .sent, 100, 100));
    try t.expect(h.take(.position, gp, .sent, 1_000, 1_000));
    try t.expect(!h.take(.position, gn, .sent, 5_999, 5_999));
    try t.expect(h.take(.position, gn, .sent, 6_000, 6_000));
    // The one that comes back waits as well.
    try t.expect(!h.take(.position, gp, .sent, 6_100, 6_100));
}

test "each value has its own holder" {
    var h: Hold(Two) = .{};
    try t.expect(h.take(.position, gp, .sent, 0, 0));
    try t.expect(h.take(.heading, gn, .sent, 0, 0));
    try t.expect(!h.take(.heading, gp, .sent, 10, 10));
}

test "a source with no name is one source" {
    var h: Hold(Two) = .{};
    try t.expect(h.take(.position, idOf(""), .sent, 0, 0));
    try t.expect(h.take(.position, idOf(""), .sent, 10, 10));
    try t.expect(!h.take(.position, gp, .sent, 20, 20));
}

test "a true heading goes before one that was made here, and keeps the value" {
    var h: Hold(Two) = .{};
    try t.expect(h.take(.heading, gp, .derived, 0, 0));
    try t.expect(!h.take(.heading, gn, .derived, 10, 10));
    try t.expect(h.take(.heading, gn, .sent, 20, 20));
    try t.expect(!h.take(.heading, gp, .derived, 30, 30));
    try t.expect(h.take(.heading, gp, .derived, 5_020, 5_020));
}

test "one source that sends both kinds is on the better one" {
    var h: Hold(Two) = .{};
    try t.expect(h.take(.heading, gp, .derived, 0, 0));
    try t.expect(h.take(.heading, gp, .sent, 10, 10));
    try t.expect(!h.take(.heading, gp, .derived, 20, 20));
}

test "an old value from the memory of a server does not hold a live one back" {
    var h: Hold(Two) = .{};
    try t.expect(h.take(.position, gp, .sent, -22_000, 0));
    // Older still: it says less than the one that is there.
    try t.expect(!h.take(.position, gn, .sent, -90_000, 0));
    try t.expect(h.take(.position, gn, .sent, 100, 100));
    // And an old value of the better kind does not push a live one out.
    try t.expect(h.take(.heading, gp, .derived, 100, 100));
    try t.expect(!h.take(.heading, gn, .sent, -22_000, 100));
}

test "a source that says it has no value lets go" {
    var h: Hold(Two) = .{};
    try t.expect(h.take(.position, gp, .sent, 0, 0));
    try t.expect(!h.drop(.position, gn, .sent));
    try t.expect(!h.drop(.position, gp, .derived));
    try t.expect(!h.take(.position, gn, .sent, 10, 10));
    try t.expect(h.drop(.position, gp, .sent));
    try t.expect(!h.drop(.position, gp, .sent));
    try t.expect(h.take(.position, gn, .sent, 20, 20));
}
