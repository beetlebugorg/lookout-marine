//! Tells a receiver that hangs from one that works.
//!
//! A receiver can hang and send its last sentence again and again. The store only
//! asks when a value came, so the chart showed that old place as live, and judged
//! the ships from it. The sentence itself gives it away: its time does not move.
//!
//! A SENTENCE WITH THE SAME TIME AND THE SAME PLACE AS THE ONE BEFORE IS NOTHING
//! NEW. Both, because a receiver whose clock stands can still say where the boat
//! goes. One with no time in it is always new. An older time is new as well: GGA
//! has no date, so its time goes back at each midnight.
//!
//! A receiver that sends ten times a second and whole seconds only repeats itself
//! too, and that does no harm: the store holds a position for 5 seconds.

const std = @import("std");
const lk = @import("lk2");
const parser = @import("parser.zig");

const Kind = enum { rmc, gga };

const Fix = struct { hour: u8, minute: u8, second: f64, lat: f64, lon: f64 };

pub const Frozen = struct {
    const Slot = struct { who: lk.SourceId, kind: Kind, last: Fix };

    /// Each talker and each kind of sentence is compared only with itself. RMC and
    /// GGA of one receiver round the same place in two ways, and a second receiver
    /// on the row must not hide the one that hangs.
    slots: [8]?Slot = @splat(null),
    next: usize = 0,

    /// True when `sentence` says what this talker has said before.
    pub fn repeats(self: *Frozen, who: lk.SourceId, sentence: parser.Sentence) bool {
        const kind: Kind, const fix = switch (sentence) {
            .rmc => |r| .{ .rmc, fixOf(r.utc, r.lat, r.lon) orelse return false },
            .gga => |g| .{ .gga, fixOf(g.utc, g.lat, g.lon) orelse return false },
            else => return false,
        };
        for (&self.slots) |*slot| {
            const s = &(slot.* orelse continue);
            if (s.who != who or s.kind != kind) continue;
            if (std.meta.eql(s.last, fix)) return true;
            s.last = fix;
            return false;
        }
        self.slots[self.next] = .{ .who = who, .kind = kind, .last = fix };
        self.next = (self.next + 1) % self.slots.len;
        return false;
    }
};

fn fixOf(utc: ?parser.Utc, lat: ?f64, lon: ?f64) ?Fix {
    const at = utc orelse return null;
    return .{ .hour = at.hour, .minute = at.minute, .second = at.second, .lat = lat orelse return null, .lon = lon orelse return null };
}

const t = std.testing;

/// Gives one sentence, without its checksum, to `f`.
fn says(f: *Frozen, body: []const u8) !bool {
    var sum: u8 = 0;
    for (body) |c| sum ^= c;
    var line: [120]u8 = undefined;
    const text = try std.fmt.bufPrint(&line, "${s}*{X:0>2}", .{ body, sum });
    return f.repeats(lk.sourceId(parser.talker(text)), try parser.parse(text));
}

test "a sentence that comes again with its old time and place is nothing new" {
    var f: Frozen = .{};
    for ([_][]const u8{
        "GPRMC,120000,A,3830.000,N,07628.000,W,6.0,90.0,250826,,,A",
        "GPGGA,120000,3830.0000,N,07628.0000,W,1,08,0.9,,M,,M,,",
    }) |old| {
        try t.expect(!try says(&f, old));
        try t.expect(try says(&f, old));
        try t.expect(try says(&f, old));
    }
    // The satellites that it counts do not make the place a new one.
    try t.expect(try says(&f, "GPGGA,120000,3830.0000,N,07628.0000,W,1,05,2.9,,M,,M,,"));
    // It works again, and the boat has not moved.
    try t.expect(!try says(&f, "GPRMC,120009,A,3830.000,N,07628.000,W,0.0,,250826,,,A"));
}

test "RMC and GGA that hang together are found, with a second receiver that works" {
    var f: Frozen = .{};
    var line: [100]u8 = undefined;
    for (0..20) |s| {
        try t.expectEqual(s > 0, try says(&f, "GPRMC,120000,A,3830.000,N,07628.000,W,6.0,90.0,250826,,,A"));
        try t.expectEqual(s > 0, try says(&f, "GPGGA,120000,3830.0004,N,07628.0004,W,1,08,0.9,,M,,M,,"));
        try t.expect(!try says(&f, try std.fmt.bufPrint(&line, "GNRMC,1200{d:0>2},A,3830.000,N,07628.000,W,6.0,90.0,250826,,,A", .{s})));
    }
}

test "a time that goes back, stands, or is missing hides no position" {
    var f: Frozen = .{};
    // Over midnight, and the receiver finds its leap seconds.
    try t.expect(!try says(&f, "GPGGA,235959,3830.0000,N,07628.0000,W,1,08,0.9,,M,,M,,"));
    try t.expect(!try says(&f, "GPGGA,000000,3830.0000,N,07628.0000,W,1,08,0.9,,M,,M,,"));
    try t.expect(!try says(&f, "GPGGA,235942,3830.0000,N,07628.0000,W,1,08,0.9,,M,,M,,"));
    // The clock stands, and the boat moves.
    try t.expect(!try says(&f, "GPGGA,235942,3830.0010,N,07628.0000,W,1,08,0.9,,M,,M,,"));
    try t.expect(!try says(&f, "GPGGA,235942,3830.0020,N,07628.0000,W,1,08,0.9,,M,,M,,"));
    // No time at all.
    for (0..3) |_| try t.expect(!try says(&f, "GPGGA,,3830.0020,N,07628.0000,W,1,08,0.9,,M,,M,,"));
}
