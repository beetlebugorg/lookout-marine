//! NMEA 0183 over TCP, from one or more gateways, on the interface 1.0.0 of the plugins.
//!
//! NMEA 0183 is the wire format of the instruments of a boat: one line for each value, with
//! a checksum. A WiFi gateway repeats these lines over TCP. This plugin reads them and gives
//! the values to the boat. The kit keeps the connections (`kit/links.zig`), and this file is
//! only what each sentence means.
//!
//! EACH CONNECTION IS A SOURCE. The app takes the first one with a good value, in the order
//! of the person.
//!
//! INSIDE ONE CONNECTION THE TALKER IS THE SOURCE. A gateway joins the whole boat into one
//! stream, with a `GP` and a `GN` receiver in it. The first talker holds a value until it is
//! silent for five seconds (`common/hold.zig`). Two receivers with the same talker look like
//! one, because the sentences have nothing else to tell them apart.
//!
//! A line with a wrong checksum, a sentence that the parser does not know, and an AIS message
//! that does not decode go away without a word: a real stream has all three all the time.
//!
//! The values get the time of this computer and not the one of the sentence. The app measures
//! their age with its own clock, and a receiver with a wrong date would send only old ones.

const std = @import("std");
const kit = @import("kit");
const nav = @import("lk2");
const parser = @import("parser.zig");
const paths = @import("paths.zig");
const datum = @import("datum.zig");
const Frozen = @import("frozen.zig").Frozen;
const boat = kit.boat;

/// The standard has 82 bytes at most. The feeder drops a longer line.
const max_line = 128;

const Links = kit.Links(struct {
    pub const list = "connections";
    pub const none = "It has no connection yet";
    pub const State = Stream;

    pub fn changed(link: *Links.Link) void {
        var room: [40]u8 = undefined;
        const text = std.mem.trim(u8, link.field("mmsi", &room), " \t");
        link.state.mmsi = nav.mmsiOf(text) orelse 0;
        link.state.no_mmsi = text.len > 0 and link.state.mmsi == 0;
    }
    /// A half sentence of the last connection has nothing to do with this one.
    pub fn opened(link: *Links.Link) void {
        link.state.feeder = parser.Feeder.init(&link.state.line);
        link.state.assembler = .{};
    }
    /// A number that is no MMSI hides nobody, and the page says so.
    pub fn note(link: *Links.Link) []const u8 {
        return if (link.state.no_mmsi) "your MMSI is not nine digits" else "";
    }
    /// It sends no wrong place any more. A connection that only broke comes back the
    /// same, and must not sound again for that.
    pub fn gone(link: *Links.Link) void {
        if (link.state.datum_of == null) return;
        var room: [80]u8 = undefined;
        boat.alarmOver(datumKey(&room, link), "");
    }
    pub const data = read;
});

/// What the stream of one gateway needs from one event to the next
const Stream = struct {
    line: [max_line]u8 = undefined,
    feeder: parser.Feeder = .{ .buf = &.{} },
    assembler: parser.Assembler = .{},
    /// The rest outlives a new connection to the same gateway: one that drops for a second
    /// does not hand the boat to the other receiver, and a receiver that hangs still hangs.
    hold: nav.Hold(paths.Path) = .{},
    variation: nav.Variation = .{},
    frozen: Frozen = .{},
    /// The receiver whose warning of its datum is up, when it was raised last, and the
    /// last latitude
    datum_of: ?nav.SourceId = null,
    datum_ms: i64 = 0,
    lat: ?f64 = null,
    /// The number of our own transponder, as the person wrote it, or 0
    mmsi: u32 = 0,
    no_mmsi: bool = false,
};

/// The MMSI of our own transponder, from its AIVDO, or 0 before one came. It is one number
/// for all connections, because another receiver on the boat hears the same transponder.
var own_mmsi: u32 = 0;
/// Where the boat was in the last minute. An echo of our transponder stands there.
var own_echo: nav.Echo = .{};

export fn work_init() void {
    Links.start();
}

fn monoMs() i64 {
    return @intFromFloat(boat.clock() * 1000);
}

fn read(link: *Links.Link, bytes: []const u8) void {
    var values: kit.Values = .{ .source = link.id() };
    var lines = link.state.feeder.feed(bytes);
    while (lines.next()) |line| {
        // The feeder gives whole lines with a good checksum.
        link.count(1);
        const sentence = parser.parse(line) catch continue;
        switch (sentence) {
            .vdm => |v| ship(link, v),
            .dtm => |d| judgeDatum(link, nav.sourceId(parser.talker(line)), d),
            else => take(link, &values, parser.talker(line), sentence),
        }
    }
    values.send();
}

fn take(link: *Links.Link, out: *kit.Values, talker: []const u8, sentence: parser.Sentence) void {
    const updates = paths.fromSentence(sentence);
    if (updates.slice().len == 0) return;
    const s = &link.state;
    const who = nav.sourceId(talker);
    // The place gets old then, so the chart says it and the alarm comes.
    if (s.frozen.repeats(who, sentence)) return;
    const now = monoMs();
    for (updates.slice()) |u| {
        if (!s.hold.take(u.path, who, .sent, now, now)) continue;
        switch (u.value) {
            .number => |v| switch (u.path) {
                .variation => s.variation.set(v, now),
                .heading_mag => {
                    out.add(u.path.text(), v, 0);
                    // No variation, no true heading: `ownship` says so.
                    const variation = u.variation orelse s.variation.get(now) orelse continue;
                    const path = paths.Path.heading_true.text();
                    if (nav.trueHeading(v, variation)) |deg| {
                        if (s.hold.take(.heading_true, who, .derived, now, now)) out.add(path, deg, 0);
                    } else if (s.hold.drop(.heading_true, who, .derived)) out.add(path, std.math.nan(f64), 0);
                },
                else => out.add(u.path.text(), v, 0),
            },
            .position => |g| {
                own_echo.here(g.lat, g.lon, now);
                s.lat = g.lat;
                out.at(g.lat, g.lon, 0);
            },
        }
    }
}

/// Raises the warning while this receiver sends positions of another datum, and ends it when
/// the same one sends good ones.
fn judgeDatum(link: *Links.Link, who: nav.SourceId, d: parser.Dtm) void {
    const s = &link.state;
    var room: [80]u8 = undefined;
    const key = datumKey(&room, link);
    var text: [160]u8 = undefined;
    if (datum.warning(&text, d, s.lat)) |body| {
        // The app drops an answered warning that nobody raises for two minutes, and the boat
        // is still beside its place then. The answer stays.
        const now = monoMs();
        if (s.datum_of == who and now - s.datum_ms < datum.again_ms) return;
        if (!boat.alarm(key, .warning, datum.title, body, 0)) return;
        s.datum_of = who;
        s.datum_ms = now;
    } else if (s.datum_of == who) {
        boat.alarmOver(key, "");
        s.datum_of = null;
    }
}

/// With a ":" before a number, the app takes it for the MMSI of a ship.
fn datumKey(out: []u8, link: *const Links.Link) []const u8 {
    return std.fmt.bufPrint(out, "datum-{s}", .{link.id()}) catch "datum";
}

/// One sentence of AIS is a part of a message. The last part brings the ship.
fn ship(link: *Links.Link, v: parser.Vdm) void {
    const msg = link.state.assembler.push(v) orelse return;
    var text: [parser.text_scratch_bytes]u8 = undefined;
    const decoded = parser.decode(msg.payload, msg.fill, &text) catch return;
    const mmsi = decoded.mmsi();
    const fields = paths.fromAis(decoded);
    const lat = if (fields) |f| f.lat else null;
    const lon = if (fields) |f| f.lon else null;
    // An AIVDO is our own transponder. As a ship it would draw the boat twice, and another
    // receiver sends the same boat as AIVDM, on top of us, so its number is kept.
    if (msg.own) {
        if (mmsi != 0) own_mmsi = mmsi;
        if (lat != null and lon != null) own_echo.here(lat.?, lon.?, monoMs());
        return;
    }
    // An echo stands where our boat was. A ship with our number at another place is a real
    // one: a tender with the number of its yacht, for example.
    if (mmsi != 0 and (mmsi == own_mmsi or mmsi == link.state.mmsi) and own_echo.hides(lat, lon, monoMs())) return;
    const f = fields orelse return;
    const nan = std.math.nan(f64);
    _ = boat.shipPublish(link.id(), f.name orelse "", &.{
        @floatFromInt(f.mmsi),
        f.lat orelse nan,
        f.lon orelse nan,
        f.sog_mps orelse none(f, "no_sog"),
        f.cog orelse none(f, "no_cog"),
        f.heading orelse none(f, "no_heading"),
        0,
        if (f.aton_type) |k| @floatFromInt(k) else nan,
        if (f.aton) 1 else nan,
        if (f.aton) @floatFromInt(@intFromBool(f.virtual_aton)) else nan,
        flag(f.off_position),
        nan,
        flag(f.under_test),
    });
}

/// A value that did not come. Infinity when the ship says that it has none now, and NaN when
/// the report says nothing about it, so the last one stays.
fn none(of: anytype, comptime says: []const u8) f64 {
    return if (@hasField(@TypeOf(of), says) and @field(of, says)) std.math.inf(f64) else std.math.nan(f64);
}

fn flag(on: ?bool) f64 {
    return if (on) |x| @floatFromInt(@intFromBool(x)) else std.math.nan(f64);
}
