//! NMEA 0183 over TCP, from one or MORE gateways.
//!
//! NMEA 0183 is the instrument network's own wire format: one line per value,
//! terminated by a checksum. A WiFi gateway on the boat repeats what the
//! network carries over TCP. This plugin reads the lines, decodes the sentences
//! it knows, and publishes them.
//!
//! Every gateway the mariner keeps is a row of the `connections` setting. The
//! library owns the connections end to end: the socket, the reconnect clock,
//! the pause switch and each row's line in the settings window. This file is
//! the protocol and nothing else: reassembly, the parse, and what each sentence
//! means.
//!
//! EACH CONNECTION PUBLISHES AS ITSELF. The store keeps one source per row, so
//! two gateways carrying position are arbitrated by its election in the
//! mariner's list order: the top row holds own ship while its fixes are fresh,
//! and the one below it takes over when they go stale.
//!
//! INSIDE ONE CONNECTION THE TALKER IS THE SOURCE. A gateway joins the whole
//! boat into one stream, with a `GP` and a `GN` receiver in it. The first talker
//! holds a value until it is silent for five seconds; `lk.Hold` has the rule.
//! Two receivers with the same talker look like one, because the sentences
//! have nothing else to tell them apart.
//!
//! A line that fails its checksum, a sentence type the parser does not decode
//! and an AIS payload that will not decode are dropped without a log line,
//! because a real stream carries all three continuously.
//!
//! The parsing is in parser.zig, the mapping in paths.zig and the settings in
//! config.zig, all three natively testable.
//!
//! TIMESTAMPS. Published values are stamped with the host's wall clock, not
//! with the UTC a sentence carries. The store measures staleness against the
//! host clock, and a replayed log (or a receiver whose date is wrong) would
//! otherwise arrive already stale.

const std = @import("std");
const lk = @import("lk2");
const parser = @import("parser.zig");
const paths = @import("paths.zig");
const cfg = @import("config.zig");
const datum = @import("datum.zig");

comptime {
    lk.plugin(@This());
}

pub const Connections = cfg.Connections;
const Connection = Connections.Connection;

/// One read's worth of raw lines for the bus, TAG blocks included. A TCP
/// read is at most 8 KiB and the tag adds ~10 bytes per ~40-byte line, so
/// this rarely fills; a line that does not fit is dropped whole.
var bus_buf: [16 * 1024]u8 = undefined;

/// True after the host refuses a publish (the grant is off), so the refusal
/// is logged once instead of once per read. GRANTS_CHANGED and reconnects
/// reset it.
var bus_denied = false;

/// The MMSI of the boat's own transponder, from its AIVDO, or 0 before one came.
/// One number for all rows, because another receiver on the boat hears the
/// same transponder.
var own_mmsi: u32 = 0;
/// Where the boat was in the last minute, from the positions that a row
/// published and that the transponder said of itself. An echo of the
/// transponder stands at one of these places.
var own_echo: lk.Echo = .{};

/// A partial sentence and a half-assembled AIS message from the last connection
/// have nothing to do with this one, so the stream starts over here.
pub fn onOpen(conn: *Connection) void {
    const s = &conn.state;
    s.feeder = parser.Feeder.init(&s.line);
    s.assembler = .{};
    // Retry the bus once per reconnect: the flag cannot tell a revoked grant
    // from a transient refusal, and a retry costs at most one log line.
    bus_denied = false;
}

pub fn onData(conn: *Connection, bytes: []const u8) void {
    const s = &conn.state;
    if (s.feeder.buf.len == 0) s.feeder = parser.Feeder.init(&s.line);
    // The TAG block depends only on the row, so build it once per read, and
    // not at all while the grant is off.
    var tag_buf: [24]u8 = undefined;
    const tag = if (bus_denied) "" else rowTag(&tag_buf, conn.place());
    var bus_len: usize = 0;
    var it = s.feeder.feed(bytes);
    while (it.next()) |line| {
        // The feeder returns complete, checksum-verified lines only, so this
        // is the connection's message rate.
        conn.count(1);
        if (tag.len > 0) appendRaw(&bus_len, tag, line);
        // A sentence type this parser does not decode — GSV, GSA, a
        // proprietary line — or one whose fields are unreadable.
        const sentence = parser.parse(line) catch continue;
        switch (sentence) {
            .vdm => |v| upsertTarget(conn, v),
            .dtm => |d| conn.state.datum.note(lk.sourceId(parser.talker(line)), d),
            else => publish(conn, parser.talker(line), sentence),
        }
    }
    // Publish the whole read as one frame: far fewer events than per-line
    // frames, and a multipart AIS group's fragments stay adjacent.
    if (bus_len > 0) {
        if (lk.busPublish("nmea0183", bus_buf[0..bus_len]) < 0) bus_denied = true;
    }
}

/// Only GRANTS_CHANGED matters here: it says whether raw lines may go on the
/// bus, arriving once after start and again on every change.
pub fn onEvent(e: lk.raw.Event) !void {
    switch (e) {
        .grants_changed => |payload| bus_denied = !lk.raw.granted(payload, "bus.publish"),
        else => {},
    }
}

/// The row's NMEA 4.10 TAG block (`\s:lk2*hh\`). It lets a consumer merging
/// several gateways tell the streams apart: multipart AIS messages
/// reassemble only within one stream.
fn rowTag(buf: []u8, place: u32) []const u8 {
    var body_buf: [16]u8 = undefined;
    const body = std.fmt.bufPrint(&body_buf, "s:lk{d}", .{place}) catch return "";
    var sum: u8 = 0;
    for (body) |c| sum ^= c;
    return std.fmt.bufPrint(buf, "\\{s}*{X:0>2}\\", .{ body, sum }) catch "";
}

/// Append one tagged line to the pending bus frame. A line that does not fit
/// is dropped whole, never split.
fn appendRaw(len: *usize, tag: []const u8, line: []const u8) void {
    const needed = tag.len + line.len + 2;
    if (len.* + needed > bus_buf.len) return;
    @memcpy(bus_buf[len.*..][0..tag.len], tag);
    @memcpy(bus_buf[len.* + tag.len ..][0..line.len], line);
    bus_buf[len.* + needed - 2] = '\r';
    bus_buf[len.* + needed - 1] = '\n';
    len.* += needed;
}

fn publish(conn: *Connection, talker: []const u8, sentence: parser.Sentence) void {
    const ups = paths.fromSentence(sentence);
    if (ups.slice().len == 0) return;
    const hold = &conn.state.hold;
    const who = lk.sourceId(talker);
    // Its place gets old in the store, so the chart says it and the alarm comes.
    if (conn.state.frozen.repeats(who, sentence)) return;
    const now = lk.monoMs();
    var p = lk.Publish.from(conn);
    for (ups.slice()) |u| {
        if (!hold.take(u.path, who, .sent, now, now)) continue;
        switch (u.value) {
            .number => |v| switch (u.path) {
                .variation => conn.state.variation.set(v, now),
                .heading_mag => {
                    p.number(u.path.text(), v);
                    // No variation, no true heading: ownship says so.
                    const variation = u.variation orelse conn.state.variation.get(now) orelse continue;
                    const path = paths.Path.heading_true.text();
                    if (lk.trueHeading(v, variation)) |deg| {
                        if (hold.take(.heading_true, who, .derived, now, now)) p.number(path, deg);
                    } else if (hold.drop(.heading_true, who, .derived)) p.clear(path);
                },
                else => p.number(u.path.text(), v),
            },
            .position => |g| {
                own_echo.here(g.lat, g.lon, now);
                judgeDatum(conn, who, g.lat);
                p.position(u.path.text(), .{ .lat = g.lat, .lon = g.lon });
            },
        }
    }
    _ = p.send();
}

/// Raises the warning while the receiver that gives the boat its place is on another
/// datum, and ends it when that one is right.
fn judgeDatum(conn: *Connection, who: lk.SourceId, lat: f64) void {
    var key_buf: [16]u8 = undefined;
    const key = datumKey(&key_buf, conn);
    var text: [160]u8 = undefined;
    const w = &conn.state.datum;
    // Lookout drops an answered warning that nobody raises for two minutes, and the
    // boat is still beside its place then. The answer stays.
    const now = lk.monoMs();
    switch (w.step(&text, who, lat, now)) {
        .nothing => {},
        .raise => |body| {
            if (lk.alertKeyed(key, .warning, datum.title, body) < 0) return;
            w.up = true;
            w.said_ms = now;
        },
        .clear => {
            _ = lk.clearAlert(key);
            w.up = false;
        },
    }
}

/// With a ":" before the number, Lookout takes it for the MMSI of a ship.
fn datumKey(buf: *[16]u8, conn: *Connection) []const u8 {
    return std.fmt.bufPrint(buf, "datum-{d}", .{conn.place()}) catch "datum";
}

/// A source that is switched off sends no wrong place any more. One that only
/// lost its line comes back the same, and must not sound again for that.
pub fn onClose(conn: *Connection) void {
    if (conn.enabled or !conn.state.datum.up) return;
    var buf: [16]u8 = undefined;
    _ = lk.clearAlert(datumKey(&buf, conn));
    conn.state.datum.up = false;
}

/// A number that is not an MMSI hides nobody, and the row says so.
pub fn connectionNote(conn: *Connection) []const u8 {
    const text = conn.cols.mmsi.text();
    return if (std.mem.trim(u8, text, " \t").len > 0 and lk.mmsiOf(text) == null) "your MMSI is not nine digits" else "";
}

/// True for the number of our own transponder: the one that an AIVDO said, or
/// the one that the mariner wrote on this row.
fn ours(conn: *Connection, mmsi: u32) bool {
    if (mmsi == 0) return false;
    return mmsi == own_mmsi or mmsi == lk.mmsiOf(conn.cols.mmsi.text());
}

/// One AIVDM sentence, which is a fragment of an AIS message. The assembler
/// answers only when the last fragment lands.
fn upsertTarget(conn: *Connection, v: parser.Vdm) void {
    const msg = conn.state.assembler.push(v) orelse return;
    var text: [parser.text_scratch_bytes]u8 = undefined;
    const decoded = parser.decode(msg.payload, msg.fill, &text) catch return;
    // AIVDO is this receiver's own transmission. Own ship comes from the
    // position sentences; upserting it as an AIS target would draw the boat
    // twice. A second receiver sends the same boat as AIVDM, and a ship that is
    // on top of us rings the collision alarm, so its number is kept.
    const fields = paths.fromAis(decoded);
    const at: ?lk.Point = if (fields) |x| (if (x.lat != null and x.lon != null) lk.Point{ .lat = x.lat.?, .lon = x.lon.? } else null) else null;
    if (msg.own) {
        if (decoded.mmsi() != 0) own_mmsi = decoded.mmsi();
        if (at) |here| own_echo.here(here.lat, here.lon, lk.monoMs());
        return;
    }
    // An echo stands where our boat was. A ship with our number at another
    // place is a real one: a tender with the number of its yacht, for example.
    if (ours(conn, decoded.mmsi())) {
        if (own_echo.hides(if (at) |a| a.lat else null, if (at) |a| a.lon else null, lk.monoMs())) return;
    }
    const f = fields orelse return;

    var u = lk.Upsert.from(conn);
    var target = lk.Target{
        .mmsi = f.mmsi,
        .at = if (f.lat != null and f.lon != null)
            lk.Point{ .lat = f.lat.?, .lon = f.lon.? }
        else
            null,
        .sog_mps = f.sog_mps,
        .cog_deg = f.cog,
        .heading_deg = f.heading,
        .no_sog = f.no_sog,
        .no_cog = f.no_cog,
        .no_heading = f.no_heading,
        .aton = f.aton,
        .aton_type = f.aton_type,
        .virtual_aton = f.virtual_aton,
        .off_position = f.off_position,
        .under_test = f.under_test,
    };
    if (f.name) |n| target.name_str.set(n);
    u.target(target);
    _ = u.send();
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

const t = @import("std").testing;

test "a raw line is tagged with its source row and appended whole or not at all" {
    var len: usize = 0;
    var t1: [24]u8 = undefined;
    var t2: [24]u8 = undefined;
    appendRaw(&len, rowTag(&t1, 1), "!AIVDM,1,1,,A,13HOI:0P0000VOHLCnHQKwvL05Ip,0*23");
    appendRaw(&len, rowTag(&t2, 2), "$GPRMC,092750.000,A,5321.6802,N,00630.3372,W,0.02,31.66,280511,,,A*43");
    // The XOR checksum of "s:lk1" is 0x7F.
    try t.expect(std.mem.startsWith(u8, bus_buf[0..len], "\\s:lk1*7F\\!AIVDM,"));
    try t.expect(std.mem.indexOf(u8, bus_buf[0..len], "\r\n\\s:lk2*7C\\$GPRMC,") != null);
    try t.expect(std.mem.endsWith(u8, bus_buf[0..len], "*43\r\n"));

    // A line past the end of the buffer is dropped whole.
    var full: usize = bus_buf.len - 4;
    appendRaw(&full, rowTag(&t1, 1), "$GPRMC,092750.000,A*68");
    try t.expectEqual(bus_buf.len - 4, full);
}
