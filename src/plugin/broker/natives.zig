//! The calls that a plugin makes, the right checked on each one, and the list that says
//! how far a call may reach. A call with no right returns -1 and is counted.

const std = @import("std");

const broker = @import("../broker.zig");
const alerts = @import("alerts.zig");
const budgets = @import("budgets.zig");
// `caps` names a local in the grant tests below, so this one is suffixed.
const caps_mod = @import("caps.zig");
const http = @import("http.zig");
const registry_json = @import("registry_json.zig");
const storage = @import("storage.zig");
const testing = @import("testing.zig");

const webio = @import("../webio.zig");
const net = @import("../net.zig");
const ais_store = @import("../aisstore.zig");

const Cap = caps_mod.Cap;
const Caps = caps_mod.Caps;
const FetchRequest = http.FetchRequest;
const Plugin = budgets.Plugin;
const level_err = caps_mod.level_err;
const level_info = caps_mod.level_info;
const level_warn = caps_mod.level_warn;
const monoMs = broker.monoMs;
const wallMs = broker.wallMs;
const atonType = registry_json.atonType;
const jsonBool = registry_json.jsonBool;
const jsonInt = registry_json.jsonInt;
const jsonNum = registry_json.jsonNum;
const writeJsonValue = registry_json.writeJsonValue;

/// Longest `http_fetch` or `ws_connect` request JSON accepted.
const request_json_max = 8 * 1024;

/// Grant check. Refusal is a log line and a -1, never a trap.
fn allow(p: *Plugin, cap: Cap, call: []const u8) bool {
    if (p.caps.contains(cap)) return true;
    p.denied += 1;
    p.broker.denied += 1;
    // Which refusal this is decides where the reader goes looking: a manifest
    // to edit, or a switch to turn back on. Saying "the manifest does not
    // request it" about a capability the manifest DOES request sends them to
    // the wrong file.
    if (p.asked.contains(cap)) {
        p.broker.say(level_err, p.id, "denied {s}: capability {s} is switched off for this plugin", .{ call, cap.name() });
    } else {
        p.broker.say(level_err, p.id, "denied {s}: manifest does not request capability {s}", .{ call, cap.name() });
    }
    return false;
}

/// Which of the plugin's sources a batch was published under. `"source"`
/// carries a connection's place in the mariner's list, counting from one; a
/// batch without it is the plugin publishing as itself.
///
/// A place the plugin does not own is a fault in the module, not a grant
/// violation, so it is said once per batch and the values still land.
fn batchSource(p: *Plugin, o: std.json.ObjectMap, call: []const u8) broker.SourceId {
    const place = jsonInt(o.get("source")) orelse return p.source;
    if (place <= 0) return p.source;
    if (place >= p.source_span) {
        p.broker.say(level_warn, p.id, "{s}: no connection {d}; published as the plugin", .{ call, place });
        return p.source;
    }
    return p.sourceAt(@intCast(place));
}

/// `{"updates":[{"path":..,"value":..,"ts":..}]}`, with an optional `"source"`
/// naming the connection it came from. A bad update is skipped and counted; a
/// batch that is not an object at all fails. The return is the number of
/// updates applied, so a plugin can see its own typos.
fn applyPublish(p: *Plugin, json: []const u8) i32 {
    const alloc = p.broker.alloc;
    var parsed = std.json.parseFromSlice(std.json.Value, alloc, json, .{}) catch {
        p.broker.say(level_warn, p.id, "publish: malformed JSON", .{});
        return -1;
    };
    defer parsed.deinit();
    if (parsed.value != .object) return -1;
    const updates = parsed.value.object.get("updates") orelse return -1;
    if (updates != .array) return -1;
    const source = batchSource(p, parsed.value.object, "publish");

    var applied: i32 = 0;
    for (updates.array.items) |u| {
        if (u != .object) continue;
        const o = u.object;
        const path = switch (o.get("path") orelse continue) {
            .string => |s| s,
            else => continue,
        };
        const ts = jsonInt(o.get("ts")) orelse wallMs();
        // The store parses the value from its JSON TEXT, so re-emit the node.
        var text: std.ArrayList(u8) = .empty;
        defer text.deinit(alloc);
        writeJsonValue(&text, alloc, o.get("value") orelse std.json.Value{ .null = {} }) catch continue;
        p.broker.vessels.set(path, text.items, ts, source) catch |e| {
            p.broker.say(level_warn, p.id, "publish {s}: {s}", .{ path, @errorName(e) });
            continue;
        };
        if (std.mem.eql(u8, path, "navigation.position") and !std.mem.eql(u8, text.items, "null")) p.brought.position = true;
        applied += 1;
    }
    return applied;
}

/// `{"targets":[...]}`, with an optional `"source"` naming the connection that
/// heard them. A bad target is skipped; the return is the number applied.
fn applyAisUpsert(p: *Plugin, json: []const u8) i32 {
    const alloc = p.broker.alloc;
    var parsed = std.json.parseFromSlice(std.json.Value, alloc, json, .{}) catch {
        p.broker.say(level_warn, p.id, "ais_upsert: malformed JSON", .{});
        return -1;
    };
    defer parsed.deinit();
    if (parsed.value != .object) return -1;
    const targets = parsed.value.object.get("targets") orelse return -1;
    if (targets != .array) return -1;
    const source = batchSource(p, parsed.value.object, "ais_upsert");

    // Eviction measures `now - ts`, so a plugin-stamped future `ts` would
    // make its target immortal. Clamped here because the store itself reads
    // no wall clock.
    const now = wallMs();
    var applied: i32 = 0;
    var heard: i64 = std.math.minInt(i64);
    for (targets.array.items) |tv| {
        if (tv != .object) continue;
        const o = tv.object;
        const mmsi = jsonInt(o.get("mmsi")) orelse continue;
        if (mmsi <= 0 or mmsi > std.math.maxInt(u32)) continue;
        const upd = ais_store.Update{
            .mmsi = @intCast(mmsi),
            .lat = jsonNum(o.get("lat")),
            .lon = jsonNum(o.get("lon")),
            // SI everywhere: `sog` on the wire is METRES PER SECOND, the same
            // unit navigation.speedOverGround carries. The AIS wire format
            // reports knots; converting is the parsing plugin's job, not the
            // store's, so nothing downstream has to ask which unit it holds.
            .sog = jsonNum(o.get("sog")),
            .cog = jsonNum(o.get("cog")),
            .heading = jsonNum(o.get("heading")),
            .no_sog = isNull(o.get("sog")),
            .no_cog = isNull(o.get("cog")),
            .no_heading = isNull(o.get("heading")),
            .name = switch (o.get("name") orelse std.json.Value{ .null = {} }) {
                .string => |s| s,
                else => null,
            },
            .aton = jsonBool(o.get("aton")),
            .aton_type = atonType(o.get("aton_type")),
            .virtual_aton = jsonBool(o.get("virtual")),
            .off_position = jsonBool(o.get("off_position")),
            .under_test = jsonBool(o.get("under_test")),
            .ts_ms = @min(jsonInt(o.get("ts")) orelse now, now),
            .now_ms = now,
        };
        p.broker.ais.upsert(upd, source) catch |e| {
            p.broker.say(level_warn, p.id, "ais_upsert {d}: {s}", .{ mmsi, @errorName(e) });
            continue;
        };
        p.brought.ships = true;
        heard = @max(heard, upd.ts_ms);
        applied += 1;
    }
    if (applied > 0) noteReport(p, heard, now, source);
    return applied;
}

/// How many targets the store has, with the age of the last report of any of them. So a
/// shell can tell an empty sea from a receiver that went silent. A server sends old
/// places too, and one of those makes the last report no older.
fn noteReport(p: *Plugin, heard: i64, now: i64, source: broker.SourceId) void {
    if (p.broker.vessels.readElected(ais_reports, now)) |last| if (last.value == .number and last.age_ms < now - heard) return;
    var buf: [20]u8 = undefined;
    const count = std.fmt.bufPrint(&buf, "{d}", .{p.broker.ais.count()}) catch return;
    p.broker.vessels.set(ais_reports, count, heard, source) catch {};
}
/// The path of that value for `lookout_boat_value`
pub const ais_reports = "ais.reports";
/// A ship at anchor sends each three minutes. With no report for longer, the value is lost.
pub const ais_silent_ms = 180_000;

/// A field that is there and says null, and not one that is left out
fn isNull(v: ?std.json.Value) bool {
    return v != null and v.? == .null;
}

/// The log level an alert of this severity goes out at: alarm at error,
/// warning at warn, notice at info.
///
/// The line has to carry the difference between "you may want to know" and
/// "act now": an alarm at info is an alarm nobody sees, and a notice at error
/// is an operator who learns to ignore red. `alerts.severityOf` decides which
/// tier the payload named.
fn alertLevel(json: []const u8) u32 {
    return switch (alerts.severityOf(json)) {
        .notice => level_info,
        .warning => level_warn,
        .alarm => level_err,
    };
}

fn alert(p: *Plugin, text: []const u8) i32 {
    defer p.broker.tellNews();
    if (!allow(p, .alerts_raise, "alert")) return -1;
    if (std.mem.trim(u8, text, " \t\r\n").len == 0) return -1;
    if (!p.broker.raiseAlert(p, text)) return -1;
    p.broker.say(alertLevel(text), p.id, "ALERT {s}", .{text});
    return 0;
}

fn tcpConnect(p: *Plugin, addr: []const u8, port: u32) i64 {
    if (!allow(p, .net_tcp_client, "tcp_connect")) return -1;
    if (port == 0 or port > 65535) return -1;
    if (!allowAddress(p, "tcp_connect", addr)) return -1;
    return p.broker.openConn(p.index, addr, @intCast(port));
}

const topicListed = caps_mod.topicListed;

// -- UDP ----------------------------------------------------------------------

fn udpOpen(p: *Plugin, port: u32) i64 {
    if (!allow(p, .net_udp, "udp_open")) return -1;
    if (port > 65535) return -1;
    if (!allowPort(p, "udp_open", @intCast(port))) return -1;
    return p.broker.openUdp(p.index, @intCast(port));
}

// -- the host allowlist ---------------------------------------------------------

/// The one host-list entry that is not a hostname. It grants THIS BOAT'S OWN
/// NETWORK and nothing beyond it.
///
/// A plugin whose server is a mariner's setting cannot have that address in its
/// manifest — a Signal K server lives at whatever the boat's network calls it.
/// Naming every private address instead would be a manifest nobody could read.
/// So `local` is the grant for "a server on the network this boat is on", which
/// is a sentence a mariner can weigh, and it still refuses the internet.
pub const local_token = "local";

/// Whether a URL's host is on the boat's own network. Judged from the TEXT, as the
/// check runs before any lookup. A public name is not local however it resolves, and
/// `net.dial` then refuses an address of the boat's network for it.
pub const isLocalHost = net.isLocalHost;

/// Whether one address is covered by a grant's list. `local` matches anything
/// on the boat's own network; everything else is an exact, case-insensitive
/// hostname match. There are no wildcards: a plugin that needs two servers
/// names two servers, and nobody has to reason about what `*.noaa.gov` covers
/// at three in the morning.
fn addressListed(list: []const []const u8, addr: []const u8) bool {
    for (list) |entry| {
        if (std.mem.eql(u8, entry, local_token)) {
            if (isLocalHost(addr)) return true;
            continue;
        }
        if (webio.sameHost(entry, addr)) return true;
    }
    return false;
}

/// Whether this plugin's `net.tcp-client` grant covers the address it is
/// dialling. Checked HERE, at the call, the way the http and ws host lists
/// are: a refused dial is a denied call that answers -1, never a trap.
///
/// The plugin holds the capability by this point, so the refusal is about
/// reach: a gateway plugin granted `local` cannot dial the internet however
/// its connection rows are filled in.
fn allowAddress(p: *Plugin, call: []const u8, addr: []const u8) bool {
    if (addressListed(p.tcp_addrs, addr)) return true;
    p.denied += 1;
    p.broker.denied += 1;
    p.broker.say(level_err, p.id, "denied {s}: {s} is not in the manifest's net.tcp-client address list", .{ call, addr });
    return false;
}

/// Whether this plugin's `net.udp` grant covers the port it is binding. Port 0
/// asks the system for whatever is free, which is not a port the mariner was
/// shown, so it is refused like any other unlisted one.
fn allowPort(p: *Plugin, call: []const u8, port: u16) bool {
    for (p.udp_ports) |granted| {
        if (granted == port) return true;
    }
    p.denied += 1;
    p.broker.denied += 1;
    p.broker.say(level_err, p.id, "denied {s}: port {d} is not in the manifest's net.udp port list", .{ call, port });
    return false;
}

/// Whether a UDP message may go to this address. The `net.udp` grant names the ports
/// of this device and no other address, so it covers the boat's own network.
fn allowTarget(p: *Plugin, host: []const u8) bool {
    if (net.isLocalTarget(host)) return true;
    p.denied += 1;
    p.broker.denied += 1;
    p.broker.say(level_err, p.id, "denied udp_send: {s} is not on the network of the boat", .{host});
    return false;
}

/// Whether this plugin's manifest named the host in `url`.
///
/// The grant is per HOST, not per capability: `net.http` on its own grants
/// nothing, and the allowlist is what the mariner consented to.
fn allowUrl(p: *Plugin, cap: Cap, call: []const u8, url_text: []const u8) bool {
    if (!allow(p, cap, call)) return false;
    const url = webio.Url.parse(url_text) catch {
        p.broker.say(level_warn, p.id, "{s}: {s} is not a URL this host can fetch", .{ call, url_text });
        return false;
    };
    const hosts = if (cap == .net_http) p.http_hosts else p.ws_hosts;
    if (addressListed(hosts, url.host)) return true;
    p.denied += 1;
    p.broker.denied += 1;
    p.broker.say(level_err, p.id, "denied {s}: {s} is not in the manifest's {s} host list", .{ call, url.host, cap.name() });
    return false;
}

// -- HTTP -----------------------------------------------------------------------

fn httpFetch(p: *Plugin, text: []const u8) i64 {
    if (text.len == 0 or text.len > request_json_max) return -1;
    const alloc = p.broker.alloc;

    var parsed = std.json.parseFromSlice(std.json.Value, alloc, text, .{}) catch {
        _ = allow(p, .net_http, "http_fetch");
        p.broker.say(level_warn, p.id, "http_fetch: malformed JSON", .{});
        return -1;
    };
    defer parsed.deinit();
    if (parsed.value != .object) return -1;
    const o = parsed.value.object;
    const url = switch (o.get("url") orelse return -1) {
        .string => |s| s,
        else => return -1,
    };
    if (!allowUrl(p, .net_http, "http_fetch", url)) return -1;

    const method = switch (o.get("method") orelse std.json.Value{ .string = "GET" }) {
        .string => |s| s,
        else => "GET",
    };
    // GET and HEAD only. A plugin that can POST can exfiltrate, and nothing in
    // the marine use cases needs one.
    if (!std.mem.eql(u8, method, "GET") and !std.mem.eql(u8, method, "HEAD")) {
        p.broker.say(level_warn, p.id, "http_fetch: method {s} is not GET or HEAD", .{method});
        return -1;
    }
    const range = switch (o.get("range") orelse std.json.Value{ .string = "" }) {
        .string => |s| s,
        else => "",
    };

    var req = FetchRequest{
        .method = alloc.dupe(u8, method) catch return -1,
        .url = undefined,
        .range = undefined,
        .headers = &.{},
    };
    req.url = alloc.dupe(u8, url) catch {
        alloc.free(req.method);
        return -1;
    };
    req.range = alloc.dupe(u8, range) catch {
        alloc.free(req.method);
        alloc.free(req.url);
        return -1;
    };
    if (o.get("headers")) |hv| {
        if (hv == .object) {
            var list: std.ArrayList(webio.Header) = .empty;
            var it = hv.object.iterator();
            while (it.next()) |kv| {
                const value = switch (kv.value_ptr.*) {
                    .string => |s| s,
                    else => continue,
                };
                if (!safeHeader(kv.key_ptr.*) or !safeHeader(value) or webio.isOwnHeader(kv.key_ptr.*)) continue;
                const name = alloc.dupe(u8, kv.key_ptr.*) catch break;
                const val = alloc.dupe(u8, value) catch {
                    alloc.free(name);
                    break;
                };
                list.append(alloc, .{ .name = name, .value = val }) catch {
                    alloc.free(name);
                    alloc.free(val);
                    break;
                };
            }
            req.headers = list.toOwnedSlice(alloc) catch &.{};
        }
    }
    return p.broker.startFetch(p.index, req);
}

/// A header name or value with a control byte in it could inject a second
/// header. Anything that is not printable ASCII is dropped, header and all.
fn safeHeader(text: []const u8) bool {
    if (text.len == 0 or text.len > 256) return false;
    for (text) |c| {
        if (c < 0x20 or c > 0x7e or c == ':') return false;
    }
    return true;
}

// -- WebSocket ------------------------------------------------------------------

fn wsConnect(p: *Plugin, text: []const u8) i64 {
    if (text.len == 0 or text.len > request_json_max) return -1;
    const alloc = p.broker.alloc;

    var parsed = std.json.parseFromSlice(std.json.Value, alloc, text, .{}) catch {
        _ = allow(p, .net_ws, "ws_connect");
        p.broker.say(level_warn, p.id, "ws_connect: malformed JSON", .{});
        return -1;
    };
    defer parsed.deinit();
    if (parsed.value != .object) return -1;
    const url = switch (parsed.value.object.get("url") orelse return -1) {
        .string => |s| s,
        else => return -1,
    };
    if (!allowUrl(p, .net_ws, "ws_connect", url)) return -1;

    // The subprotocols go out as one comma-separated header, which is how RFC
    // 6455 writes a list.
    var protocols: std.ArrayList(u8) = .empty;
    defer protocols.deinit(alloc);
    if (parsed.value.object.get("protocols")) |pv| {
        if (pv == .array) {
            for (pv.array.items) |item| {
                const name = switch (item) {
                    .string => |s| s,
                    else => continue,
                };
                if (!safeHeader(name)) continue;
                if (protocols.items.len > 0) protocols.appendSlice(alloc, ", ") catch break;
                protocols.appendSlice(alloc, name) catch break;
            }
        }
    }
    const url_owned = alloc.dupe(u8, url) catch return -1;
    const proto_owned = alloc.dupe(u8, protocols.items) catch {
        alloc.free(url_owned);
        return -1;
    };
    return p.broker.openWs(p.index, url_owned, proto_owned);
}

// -- storage ---------------------------------------------------------------------

// -- files -------------------------------------------------------------------------

// -- a plugin that the app runs ---------------------------------------------------

/// What a guest (`../guest.zig`) can ask for. The words beside each one are its `text`
/// and its `more`, and `handle` is the connection.
pub const Serve = enum(c_int) {
    /// A batch as in `publish`
    publish,
    /// A batch as in `ais_upsert`
    ships,
    /// An alert as in `alert`
    alarm,
    /// `{"key":...}`
    alarm_over,
    /// The host, and the port as text. The result is the connection.
    tcp,
    /// The port as text
    udp,
    /// `{"url":...,"protocols":[...]}`
    web_socket,
    /// `{"url":...}`
    http,
    /// The bytes. 1 when they went out or wait to go.
    send,
    /// The connection ends.
    end,
    /// The key, or "" for all of them (`Broker.storageAll`). The result is the size of
    /// the value, and `out` has it when it fits.
    load,
    /// The key and the value
    save,
    /// The person changed its settings. A connection that they switched off takes its
    /// position with it, and that is no news to them.
    changed,
};

/// One call of a guest, with its checks and limits.
/// -1 when it is refused.
pub fn serve(p: *Plugin, what: Serve, handle: i64, text: []const u8, more: []const u8, out: []u8) i64 {
    const b = p.broker;
    switch (what) {
        .publish, .ships => {
            defer b.tellNews();
            if (what == .publish) return if (allow(p, .vessel_publish, "publish")) applyPublish(p, text) else -1;
            return if (allow(p, .ais_publish, "ships")) applyAisUpsert(p, text) else -1;
        },
        .alarm => return alert(p, text),
        .alarm_over => {
            defer b.tellNews();
            if (!allow(p, .alerts_raise, "alarm-over")) return -1;
            b.clearAlert(p, text);
            return 0;
        },
        .tcp => return tcpConnect(p, text, std.fmt.parseInt(u16, more, 10) catch return -1),
        .udp => return udpOpen(p, std.fmt.parseInt(u16, text, 10) catch return -1),
        .web_socket => return wsConnect(p, text),
        .http => return httpFetch(p, text),
        .send => {
            // The kind of the connection says which right it needs.
            const cap = b.kindOf(p.index, handle) orelse return -1;
            if (!allow(p, cap, "send") or !p.chargeWire("send", text.len)) return -1;
            const sent = switch (cap) {
                .net_tcp_client => b.sendConn(p.index, handle, text),
                .net_ws => b.sendWs(p.index, handle, text),
                else => -1,
            };
            return if (sent < 0) -1 else 1;
        },
        // Each of these looks for its own kind of connection only.
        .end => {
            b.requestClose(p.index, handle);
            b.closeUdp(p.index, handle);
            b.closeWs(p.index, handle);
            return 0;
        },
        .load => {
            if (!allow(p, .storage, "store-get")) return -1;
            return if (text.len == 0) b.storageAll(p.index, out) else b.storageGet(p.index, text, out);
        },
        .changed => {
            b.forgetFix(p.index);
            return 0;
        },
        .save => return if (allow(p, .storage, "store-set")) b.storagePut(p.index, text, more) else -1,
    }
}

const t = std.testing;
const Fixture = testing.Fixture;

// -- publishing ------------------------------------------------------------------------

/// A plugin with a connection list, as the host builds one: its own source id
/// and one for each of the eight rows a list holds, registered in ascending
/// order so a row's place is its rank. The eight is the host's cap, which this
/// layer sits below and cannot import.
fn withConnections(fx: *Fixture, id: []const u8, base: broker.SourceId) !Plugin {
    const p = Plugin{
        .broker = &fx.br,
        .index = 0,
        .id = id,
        .source = base,
        .source_span = 1 + 8,
        .caps = Caps.empty,
    };
    for (0..p.source_span) |k| {
        try fx.vessels.registerSource(base + @as(broker.SourceId, @intCast(k)));
    }
    return p;
}

/// `{"source":n,"updates":[{"path":..,"value":{lat,lon},"ts":..}]}`.
fn positionBatch(buf: []u8, place: u32, lat: f64, ts_ms: i64) ![]const u8 {
    return std.fmt.bufPrint(
        buf,
        "{{\"source\":{d},\"updates\":[{{\"path\":\"navigation.position\"," ++
            "\"value\":{{\"lat\":{d},\"lon\":-76.48}},\"ts\":{d}}}]}}",
        .{ place, lat, ts_ms },
    );
}

test "two connections of one plugin publish as two sources" {
    const a = t.allocator;
    const fx = try Fixture.init(a);
    defer fx.deinit(a);

    var p = try withConnections(fx, "org.beetlebug.nmea0183", 1);
    try fx.br.registerPlugin(&p);

    // Two gateways on one plugin, both carrying position, both fresh, writing
    // in turn the way two sockets do. The first row is off Annapolis; the
    // second reads thirty miles north of it.
    var buf: [192]u8 = undefined;
    var ts: i64 = 1_000;
    while (ts <= 4_000) : (ts += 1_000) {
        try t.expectEqual(@as(i32, 1), applyPublish(&p, try positionBatch(&buf, 1, 38.98, ts)));
        try t.expectEqual(@as(i32, 1), applyPublish(&p, try positionBatch(&buf, 2, 39.5, ts)));

        // The election holds the first row for as long as its fixes are fresh,
        // so own ship stays where the first gateway puts it instead of walking
        // north and back with every sentence.
        const r = fx.vessels.readElected("navigation.position", ts).?;
        try t.expectEqual(p.sourceAt(1), r.source);
        try t.expectApproxEqAbs(@as(f64, 38.98), r.value.position.lat, 1e-9);
    }

    // The first gateway goes quiet. Past its staleness window the second row
    // holds own ship on its own, and it is not flagged stale: it never stopped.
    _ = applyPublish(&p, try positionBatch(&buf, 2, 39.5, 10_000));
    const over = fx.vessels.readElected("navigation.position", 10_000).?;
    try t.expectEqual(p.sourceAt(2), over.source);
    try t.expect(!over.stale);
    try t.expectApproxEqAbs(@as(f64, 39.5), over.value.position.lat, 1e-9);

    // The first gateway speaks again and takes own ship back.
    _ = applyPublish(&p, try positionBatch(&buf, 1, 38.98, 10_100));
    try t.expectEqual(p.sourceAt(1), fx.vessels.readElected("navigation.position", 10_100).?.source);
}

test "a batch names its connection, and a place the plugin does not own is said out loud" {
    const a = t.allocator;
    const fx = try Fixture.init(a);
    defer fx.deinit(a);

    var p = try withConnections(fx, "org.beetlebug.nmea0183", 1);
    try fx.br.registerPlugin(&p);

    // No `source` is the plugin publishing as itself, which is what a plugin
    // with no connection list does and what every older module sends.
    _ = applyPublish(&p, "{\"updates\":[{\"path\":\"navigation.headingTrue\",\"value\":271,\"ts\":0}]}");
    try t.expectEqual(p.source, fx.vessels.readElected("navigation.headingTrue", 0).?.source);

    // A place past the block is a fault in the module. The value still lands,
    // under the plugin, because losing a fix to a numbering bug is worse than
    // losing the provenance of one.
    _ = applyPublish(&p, "{\"source\":99,\"updates\":[{\"path\":\"navigation.magneticVariation\",\"value\":-11,\"ts\":0}]}");
    try t.expectEqual(p.source, fx.vessels.readElected("navigation.magneticVariation", 0).?.source);
    try t.expect(fx.sink.has("no connection 99"));
}

test "AIS targets carry the connection that heard them" {
    const a = t.allocator;
    const fx = try Fixture.init(a);
    defer fx.deinit(a);

    var p = try withConnections(fx, "org.beetlebug.nmea0183", 1);
    try fx.br.registerPlugin(&p);

    const first = "{\"source\":1,\"targets\":[{\"mmsi\":899000111,\"lat\":38.98,\"lon\":-76.48,\"ts\":0}]}";
    const second = "{\"source\":2,\"targets\":[{\"mmsi\":899000222,\"lat\":39.5,\"lon\":-76.48,\"ts\":0}]}";
    try t.expectEqual(@as(i32, 1), applyAisUpsert(&p, first));
    try t.expectEqual(@as(i32, 1), applyAisUpsert(&p, second));
    try t.expectEqual(p.sourceAt(1), fx.ais.get(899000111).?.source);
    try t.expectEqual(p.sourceAt(2), fx.ais.get(899000222).?.source);

    // One receiver switched off takes its own targets and leaves the other's.
    try t.expectEqual(@as(usize, 1), try fx.ais.clearSource(p.sourceAt(1)));
    try t.expectEqual(@as(usize, 1), fx.ais.count());
}

test "the last report of any ship has its age, and an old place from a server makes it no older" {
    const fx = try Fixture.init(t.allocator);
    defer fx.deinit(t.allocator);
    try fx.vessels.setFamilyStaleness(ais_reports, ais_silent_ms);
    var p = try withConnections(fx, "org.beetlebug.nmea0183", 1);
    try fx.br.registerPlugin(&p);
    const now = wallMs();
    // Nobody was heard yet.
    try t.expectEqual(.none, fx.vessels.reading(ais_reports, now).state);

    var buf: [160]u8 = undefined;
    for ([_][2]i64{ .{ 899000111, 20_000 }, .{ 899000222, 3_600_000 } }) |one| {
        const text = try std.fmt.bufPrint(&buf, "{{\"source\":1,\"targets\":[{{\"mmsi\":{d},\"lat\":38.98,\"lon\":-76.48,\"ts\":{d}}}]}}", .{ one[0], now - one[1] });
        try t.expectEqual(@as(i32, 1), applyAisUpsert(&p, text));
        const r = fx.vessels.reading(ais_reports, now);
        try t.expectEqual(.live, r.state);
        try t.expectEqual(@as(f64, 20), r.age_s);
    }
    try t.expectEqual(.lost, fx.vessels.reading(ais_reports, now + ais_silent_ms).state);
}

test "an alert's severity picks the log level it goes out at" {
    try t.expectEqual(level_err, alertLevel("{\"severity\":\"alarm\",\"title\":\"CPA\"}"));
    try t.expectEqual(level_warn, alertLevel("{\"severity\":\"warning\",\"title\":\"shallow\"}"));
    try t.expectEqual(level_info, alertLevel("{\"severity\":\"notice\",\"title\":\"waypoint\"}"));
    try t.expectEqual(level_info, alertLevel("{\"severity\":\"caution\",\"title\":\"wind\"}"));
    // A severity nobody recognises, or none at all, is treated as an alarm.
    try t.expectEqual(level_err, alertLevel("{\"severity\":\"whatever\"}"));
    try t.expectEqual(level_err, alertLevel("{\"title\":\"no severity here\"}"));
    // The body must not decide the level: only the severity field is read.
    try t.expectEqual(level_err, alertLevel("{\"severity\":\"alarm\",\"body\":\"notice the warning\"}"));
}

// -- the grants ------------------------------------------------------------------------

test "every mediated call is refused without its capability, and named in the log" {
    const a = t.allocator;
    const fx = try Fixture.init(a);
    defer fx.deinit(a);
    const b = &fx.br;

    var p = Plugin{ .broker = b, .index = 0, .id = "org.beetlebug.greedy", .source = 1, .caps = Caps.empty };
    const gated = [_]Cap{ .net_udp, .net_http, .net_ws, .storage, .files };
    for (gated, 0..) |cap, i| {
        try t.expect(!allow(&p, cap, cap.name()));
        try t.expectEqual(@as(u32, @intCast(i + 1)), p.denied);
    }
    // The same call with the grant in place is allowed and counts nothing.
    p.caps.insert(.storage);
    try t.expect(allow(&p, .storage, "storage_get"));
    try t.expectEqual(@as(u32, gated.len), p.denied);

    // Nothing above was in the manifest, so every refusal said so.
    try t.expect(fx.sink.has("denied net.udp: manifest does not request capability net.udp"));

    // A capability the manifest DOES ask for, switched off by the mariner,
    // reads differently: the reader has a switch to find, not a manifest to
    // edit.
    var asked = Caps.empty;
    asked.insert(.alerts_raise);
    var q = Plugin{
        .broker = b,
        .index = 1,
        .id = "org.beetlebug.revoked",
        .source = 2,
        .caps = Caps.empty,
        .asked = asked,
    };
    try t.expect(!allow(&q, .alerts_raise, "alert"));
    try t.expect(fx.sink.has("denied alert: capability alerts.raise is switched off for this plugin"));
}

test "a URL outside the manifest's host list is refused before a socket opens" {
    const a = t.allocator;
    const fx = try Fixture.init(a);
    defer fx.deinit(a);
    const b = &fx.br;

    var caps = Caps.empty;
    caps.insert(.net_http);
    caps.insert(.net_ws);
    var p = Plugin{
        .broker = b,
        .index = 0,
        .id = "org.beetlebug.grib",
        .source = 1,
        .caps = caps,
        .http_hosts = &.{"nomads.ncep.noaa.gov"},
        .ws_hosts = &.{"demo.signalk.org"},
    };

    try t.expect(allowUrl(&p, .net_http, "http_fetch", "https://nomads.ncep.noaa.gov/cgi-bin/x.pl?f=1"));
    // The match is on the host and ignores case, the port and the path.
    try t.expect(allowUrl(&p, .net_http, "http_fetch", "http://NOMADS.ncep.NOAA.gov:8080/other"));
    try t.expectEqual(@as(u32, 0), p.denied);

    // A neighbouring name, a subdomain and the other capability's host are all
    // outside the list: there are no wildcards and no shared list.
    try t.expect(!allowUrl(&p, .net_http, "http_fetch", "https://nomads.ncep.noaa.gov.evil.test/x"));
    try t.expect(!allowUrl(&p, .net_http, "http_fetch", "https://tiles.ncep.noaa.gov/x"));
    try t.expect(!allowUrl(&p, .net_http, "http_fetch", "https://demo.signalk.org/x"));
    try t.expect(!allowUrl(&p, .net_ws, "ws_connect", "wss://nomads.ncep.noaa.gov/x"));
    try t.expectEqual(@as(u32, 4), p.denied);

    // Something that is not a URL is refused too, and is not counted as a
    // grant violation: it is a plugin with a bug, not one exceeding its grant.
    try t.expect(!allowUrl(&p, .net_http, "http_fetch", "nomads.ncep.noaa.gov"));
    try t.expectEqual(@as(u32, 4), p.denied);
    try t.expect(!allowUrl(&p, .net_http, "http_fetch", "ftp://nomads.ncep.noaa.gov/x"));

    // A plugin with the capability and no hosts can reach nothing, which is
    // what an ungranted plugin looks like from here.
    var bare = Plugin{ .broker = b, .index = 0, .id = "org.beetlebug.bare", .source = 1, .caps = caps };
    try t.expect(!allowUrl(&bare, .net_http, "http_fetch", "https://nomads.ncep.noaa.gov/x"));
}

test "a plugin granted local dials the boat's network and nothing beyond it" {
    const a = t.allocator;
    const fx = try Fixture.init(a);
    defer fx.deinit(a);
    const b = &fx.br;

    var caps = Caps.empty;
    caps.insert(.net_tcp_client);
    var p = Plugin{
        .broker = b,
        .index = 0,
        .id = "org.beetlebug.nmea0183",
        .source = 1,
        .caps = caps,
        .tcp_addrs = &.{local_token},
    };

    // The boat's own network: loopback, the three private ranges, link-local,
    // IPv6 unique-local, and the names mDNS serves. This is every address a
    // mariner's gateway can actually be at.
    for ([_][]const u8{
        "127.0.0.1",     "localhost",   "10.0.1.7",
        "172.16.4.1",    "192.168.1.1", "169.254.3.9",
        "gateway.local", "fd00::1",     "::1",
    }) |addr| {
        try t.expect(allowAddress(&p, "tcp_connect", addr));
    }
    try t.expectEqual(@as(u32, 0), p.denied);

    // The internet, however the address is written. A gateway plugin that is
    // handed a public address in its connection rows does not dial it.
    for ([_][]const u8{
        "example.com", "8.8.8.8", "172.32.0.1", "11.0.0.1", "192.169.1.1", "2606:4700::1",
    }) |addr| {
        try t.expect(!allowAddress(&p, "tcp_connect", addr));
    }
    try t.expectEqual(@as(u32, 6), p.denied);
    try t.expectEqual(@as(u32, 6), b.denied);
    try t.expect(fx.sink.has("denied tcp_connect: example.com is not in the manifest's net.tcp-client address list"));

    // A named address is exact and case-insensitive, and grants nothing else.
    var named = Plugin{
        .broker = b,
        .index = 0,
        .id = "org.example.cloud",
        .source = 1,
        .caps = caps,
        .tcp_addrs = &.{"tiles.example.org"},
    };
    try t.expect(allowAddress(&named, "tcp_connect", "TILES.example.ORG"));
    try t.expect(!allowAddress(&named, "tcp_connect", "a.tiles.example.org"));
    try t.expect(!allowAddress(&named, "tcp_connect", "127.0.0.1"));

    // The capability with no addresses reaches nothing, which is what an
    // ungranted plugin looks like from here.
    var nowhere = Plugin{ .broker = b, .index = 0, .id = "org.example.bare", .source = 1, .caps = caps };
    try t.expect(!allowAddress(&nowhere, "tcp_connect", "127.0.0.1"));
}

test "a udp grant binds the ports it named and no others" {
    const a = t.allocator;
    const fx = try Fixture.init(a);
    defer fx.deinit(a);
    const b = &fx.br;

    var caps = Caps.empty;
    caps.insert(.net_udp);
    var p = Plugin{
        .broker = b,
        .index = 0,
        .id = "org.example.listener",
        .source = 1,
        .caps = caps,
        .udp_ports = &.{ 10110, 4001 },
    };
    try t.expect(allowPort(&p, "udp_open", 10110));
    try t.expect(allowPort(&p, "udp_open", 4001));
    try t.expectEqual(@as(u32, 0), p.denied);

    // A neighbouring port, and the ephemeral bind: neither is a port the
    // mariner was shown.
    try t.expect(!allowPort(&p, "udp_open", 10111));
    try t.expect(!allowPort(&p, "udp_open", 0));
    try t.expectEqual(@as(u32, 2), p.denied);
    try t.expect(fx.sink.has("denied udp_open: port 10111 is not in the manifest's net.udp port list"));

    // A message goes to the boat's network, and not to the internet.
    try t.expect(allowTarget(&p, "192.168.1.255"));
    try t.expect(!allowTarget(&p, "8.8.8.8"));
    try t.expectEqual(@as(u32, 3), p.denied);
}

test "the local token grants this boat's network and not the internet" {
    // Loopback, the three private ranges, link-local and the mDNS names.
    for ([_][]const u8{
        "localhost",      "LocalHost",     "127.0.0.1",     "10.0.0.9",
        "10.255.255.254", "172.16.0.1",    "172.31.255.1",  "192.168.1.9",
        "169.254.3.4",    "signalk.local", "SignalK.Local", "::1",
        "fd00::1",        "fe80::1",
    }) |h| try t.expect(isLocalHost(h));

    // Everything else, including the addresses next to a private range and a
    // public name that could resolve into one.
    for ([_][]const u8{
        "nomads.ncep.noaa.gov",    "8.8.8.8",     "172.15.0.1", "172.32.0.1",
        "192.169.1.1",             "11.0.0.1",    "local",      "notlocal",
        "010.0.0.1",               "10.0.0.+1",   "10.0..1",    "fd::1",
        "example.local.evil.test", "2001:db8::1", "",
    }) |h| try t.expect(!isLocalHost(h));
}

test "a local grant lets a mariner's own server through and stops a public one" {
    const a = t.allocator;
    const fx = try Fixture.init(a);
    defer fx.deinit(a);

    var caps = Caps.empty;
    caps.insert(.net_ws);
    var p = Plugin{
        .broker = &fx.br,
        .index = 0,
        .id = "org.beetlebug.signalk",
        .source = 1,
        .caps = caps,
        .ws_hosts = &.{local_token},
    };

    // The address a mariner types for the server on their own boat.
    try t.expect(allowUrl(&p, .net_ws, "ws_connect", "ws://10.0.0.9:8375/signalk/v1/stream"));
    try t.expect(allowUrl(&p, .net_ws, "ws_connect", "ws://signalk.local:3000/signalk/v1/stream"));
    try t.expectEqual(@as(u32, 0), p.denied);
    // A server somewhere else is still refused: `local` is not a wildcard.
    try t.expect(!allowUrl(&p, .net_ws, "ws_connect", "wss://demo.signalk.org/signalk/v1/stream"));
    try t.expectEqual(@as(u32, 1), p.denied);
}
