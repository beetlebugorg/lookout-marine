//! The platform socket layer the plugin I/O uses. TCP, UDP, poll, name
//! resolution and the two kernel32 clocks, stated once for POSIX and once for
//! Winsock.
//!
//! WHY THIS IS ITS OWN FILE. broker.zig owns the poll loop and webio.zig owns
//! HTTP and WebSocket framing, and both need the same sockets. Everything
//! platform-specific about a plugin socket is here and nowhere else.
//!
//! POSIX and Winsock disagree on four things that reach the caller. A handle is
//! a small signed fd on POSIX and an opaque unsigned SOCKET on Windows, so -1 is
//! not the sentinel and `>= 0` is not the test — hence `invalid` and `valid`. An
//! error is in errno on POSIX and in WSAGetLastError on Windows. read/write
//! serve any POSIX fd but no Windows socket, which needs recv/send. And a socket
//! timeout is a timeval on POSIX and a millisecond DWORD on Windows. Two flags
//! say where the two poll calls differ; the broker reads them, so the difference
//! is stated once.

const std = @import("std");
const builtin = @import("builtin");

/// When the kernel starts probing an idle connection, how often it repeats,
/// and how many unanswered probes end it. Roughly a minute from the last byte
/// to a dead socket.
///
/// A source that loses power sends neither FIN nor RST, and a reader that
/// never writes provokes nothing, so without this the connection stays
/// ESTABLISHED for as long as the process runs. The platform defaults are no
/// use here: Darwin waits two hours before the first probe.
///
/// This is the backstop, not the detector. A plugin's own silence timer sees
/// a feed that stopped while its peer is still answering, which no keepalive
/// can, and it fires first.
pub const keepalive_idle_s = 30;
pub const keepalive_interval_s = 10;
pub const keepalive_count = 3;

/// One resolved candidate address, copied out of the resolver's own list so
/// that list is freed before the connect. 128 bytes is a sockaddr_storage.
pub const Addr = struct {
    family: i32,
    socktype: i32,
    protocol: i32,
    len: u32,
    raw: [128]u8 align(8),
};

/// Candidates kept per name. A name with more records than this keeps the
/// first eight; the rest are not tried.
pub const max_addrs = 8;

const impl = if (builtin.os.tag == .windows) @import("net_windows.zig") else @import("net_posix.zig");

pub const Socket = impl.Socket;
pub const invalid = impl.invalid;
pub const pollfd = impl.pollfd;
pub const POLL = impl.POLL;
pub const poll_misses_connect_error = impl.poll_misses_connect_error;
pub const poll_needs_events = impl.poll_needs_events;

pub const valid = impl.valid;
pub const poll = impl.poll;
pub const close = impl.close;
pub const setNonBlocking = impl.setNonBlocking;
pub const setBlocking = impl.setBlocking;
pub const setTimeouts = impl.setTimeouts;
pub const setKeepAlive = impl.setKeepAlive;
pub const recv = impl.recv;
pub const send = impl.send;
pub const retryable = impl.retryable;
pub const soError = impl.soError;
pub const shutdownWrite = impl.shutdownWrite;
pub const shutdownBoth = impl.shutdownBoth;
pub const resolve = impl.resolve;
pub const resolveNumeric = impl.resolveNumeric;
pub const socket = impl.socket;
pub const connect = impl.connect;
pub const wakePair = impl.wakePair;
pub const drainWake = impl.drainWake;
pub const listen4 = impl.listen4;
pub const accept = impl.accept;
pub const noSigPipe = impl.noSigPipe;
pub const udpBind = impl.udpBind;
pub const udpSendTo = impl.udpSendTo;
pub const udpRecv = impl.udpRecv;
pub const udpPort = impl.udpPort;

/// True when the TEXT of a host is on the boat's own network. It covers loopback,
/// the three RFC 1918 ranges, RFC 3927 link-local, IPv6 loopback, RFC 4193
/// unique-local and IPv6 link-local, and the `.local` names mDNS serves.
///
/// A number with a zero in front is no address here: the resolver reads it as octal,
/// so `010.0.0.1` is 8.0.0.1.
pub fn isLocalHost(host: []const u8) bool {
    if (std.ascii.eqlIgnoreCase(host, "localhost")) return true;
    if (host.len > 6 and std.ascii.endsWithIgnoreCase(host, ".local")) return true;
    if (std.mem.eql(u8, host, "::1")) return true;

    if (std.mem.indexOfScalar(u8, host, ':')) |colon| {
        // An IPv6 literal. fc00::/7 is unique-local, fe80::/10 link-local.
        if (colon != 4) return false;
        const head = std.fmt.parseInt(u16, host[0..4], 16) catch return false;
        return head & 0xfe00 == 0xfc00 or head & 0xffc0 == 0xfe80;
    }

    var parts: [4]u8 = undefined;
    var count: usize = 0;
    var it = std.mem.splitScalar(u8, host, '.');
    while (it.next()) |piece| {
        if (count == parts.len or piece.len == 0 or (piece.len > 1 and piece[0] == '0')) return false;
        for (piece) |c| if (!std.ascii.isDigit(c)) return false;
        parts[count] = std.fmt.parseInt(u8, piece, 10) catch return false;
        count += 1;
    }
    if (count != 4) return false;
    return switch (parts[0]) {
        10, 127 => true,
        172 => parts[1] >= 16 and parts[1] <= 31,
        192 => parts[1] == 168,
        169 => parts[1] == 254,
        else => false,
    };
}

/// True when a UDP message to this literal stays on the boat: a device on its network,
/// all of them, or a group of receivers.
pub fn isLocalTarget(host: []const u8) bool {
    if (isLocalHost(host)) return true;
    if (std.mem.eql(u8, host, "255.255.255.255")) return true;
    // Only a group that no router sends on: 224.0.0.0/24 and 239.0.0.0/8, ff01::, ff02::, ff05::
    const start = [_][]const u8{ "224.0.0.", "239.", "ff01:", "ff02:", "ff05:" };
    for (start) |text| if (std.ascii.startsWithIgnoreCase(host, text)) return true;
    return false;
}

/// True when an address belongs to no server on the internet: this device, the
/// boat's own network, the network of a provider, or a group of receivers.
fn isInside(a: *const Addr) bool {
    return switch (a.len) {
        // sockaddr_in and sockaddr_in6, which each system lays out alike
        16 => isInside4(a.raw[4..8].*),
        28 => isInside6(a.raw[8..24].*),
        else => true,
    };
}

fn isInside4(b: [4]u8) bool {
    return switch (b[0]) {
        0, 10, 127, 224...255 => true,
        100 => b[1] & 0xc0 == 64,
        169 => b[1] == 254,
        172 => b[1] & 0xf0 == 16,
        192 => b[1] == 168,
        else => false,
    };
}

fn isInside6(b: [16]u8) bool {
    // An IPv4 address in an IPv6 one: mapped, and the way of a phone network (NAT64)
    const mapped = std.mem.allEqual(u8, b[0..10], 0) and b[10] == 0xff and b[11] == 0xff;
    const nat64 = std.mem.eql(u8, b[0..4], &.{ 0, 0x64, 0xff, 0x9b }) and std.mem.allEqual(u8, b[4..12], 0);
    if (mapped or nat64) return isInside4(b[12..16].*);
    // Only 2000::/3 is the internet.
    return b[0] & 0xe0 != 0x20;
}

/// The addresses of `host` that a plugin may reach. The grant is for the text of a
/// host, and the owner of a public name chooses its address. So a public name leads
/// only to the internet, and never into the network of the boat. A device on the boat
/// with a public IPv6 address looks like the internet here.
fn resolveFor(host: []const u8, port: u16, out: *[max_addrs]Addr) ![]Addr {
    const n = try resolve(host, port, out);
    if (isLocalHost(host)) return out[0..n];
    var kept: usize = 0;
    for (0..n) |i| if (!isInside(&out[i])) {
        out[kept] = out[i];
        kept += 1;
    };
    if (kept == 0) return error.PublicNameOfLocalAddress;
    return out[0..kept];
}

/// Resolve `host` and start a NON-BLOCKING connect. The socket comes back
/// mid-handshake; the caller's poll loop completes it on POLLOUT.
pub fn dial(host: []const u8, port: u16) !Socket {
    var addrs: [max_addrs]Addr = undefined;
    for (try resolveFor(host, port, &addrs)) |*a| {
        const s = socket(a);
        if (!valid(s)) continue;
        setNonBlocking(s);
        setKeepAlive(s);
        if (connect(s, a)) return s;
        close(s);
    }
    return error.ConnectFailed;
}

/// Resolve `host`, connect, and hand back a BLOCKING socket with `timeout_ms`
/// on every later read and write. For a thread that owns one socket and nothing
/// else: an HTTP fetch or a WebSocket. The poll loop uses `dial` instead.
///
/// The connect itself is made non-blocking and waited for with a poll, because
/// the kernel's own connect timeout is over a minute on macOS and a fetch that
/// hangs for a minute holds the application's shutdown for a minute.
pub fn dialBlocking(host: []const u8, port: u16, timeout_ms: u32) !Socket {
    var addrs: [max_addrs]Addr = undefined;
    for (try resolveFor(host, port, &addrs)) |*a| {
        const s = socket(a);
        if (!valid(s)) continue;
        setNonBlocking(s);
        setKeepAlive(s);
        if (!connect(s, a)) {
            close(s);
            continue;
        }
        var fds = [_]pollfd{.{ .fd = s, .events = POLL.OUT, .revents = 0 }};
        if (poll(&fds, @intCast(timeout_ms)) == 0 or soError(s) != 0) {
            close(s);
            continue;
        }
        setBlocking(s);
        setTimeouts(s, timeout_ms);
        return s;
    }
    return error.ConnectFailed;
}

/// kernel32 entry points. Declared here rather than taken from std: Zig 0.16's
/// std.os.windows.kernel32 carries none of them, and the WINAPI convention is
/// required for a correct x86 build (src/lock.zig takes the same posture).
pub const win = struct {
    pub extern "kernel32" fn Sleep(ms: u32) callconv(.winapi) void;
    pub extern "kernel32" fn QueryPerformanceCounter(v: *i64) callconv(.winapi) i32;
    pub extern "kernel32" fn QueryPerformanceFrequency(v: *i64) callconv(.winapi) i32;
    pub extern "kernel32" fn GetSystemTimeAsFileTime(ft: *[2]u32) callconv(.winapi) void;
};

test "a public name leads only to the internet" {
    const t = std.testing;
    for ([_][4]u8{ .{ 127, 0, 0, 1 }, .{ 10, 0, 0, 1 }, .{ 192, 168, 1, 1 }, .{ 172, 31, 0, 1 }, .{ 169, 254, 1, 1 }, .{ 100, 64, 0, 1 }, .{ 0, 0, 0, 0 }, .{ 255, 255, 255, 255 } }) |b| {
        try t.expect(isInside4(b));
        try t.expect(isInside6(.{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff } ++ b));
        try t.expect(isInside6(.{ 0, 0x64, 0xff, 0x9b, 0, 0, 0, 0, 0, 0, 0, 0 } ++ b));
    }
    for ([_][4]u8{ .{ 8, 8, 8, 8 }, .{ 172, 32, 0, 1 }, .{ 100, 128, 0, 1 }, .{ 192, 169, 0, 1 } }) |b| {
        try t.expect(!isInside4(b));
        try t.expect(!isInside6(.{ 0, 0x64, 0xff, 0x9b, 0, 0, 0, 0, 0, 0, 0, 0 } ++ b));
    }
    for ([_]struct { [2]u8, bool }{ .{ .{ 0xfd, 0 }, true }, .{ .{ 0xfe, 0x80 }, true }, .{ .{ 0xff, 2 }, true }, .{ .{ 0, 0 }, true }, .{ .{ 0x20, 1 }, false }, .{ .{ 0x26, 7 }, false } }) |c|
        try t.expectEqual(c[1], isInside6(c[0] ++ .{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1 }));
}

test "a dial goes to this device only when the text says so" {
    const t = std.testing;
    var port: u16 = 0;
    const s = try listen4(&port);
    defer close(s);
    close(try dialBlocking("127.0.0.1", port, 1000));
    close(try dial("localhost", port));
    // The resolver reads each of these as an address of this device or of the network,
    // and the rule of the hosts takes none of them for one.
    for ([_][]const u8{ "127.1", "0.0.0.0", "::ffff:127.0.0.1" }) |host| {
        try t.expect(!isLocalHost(host));
        try t.expectError(error.PublicNameOfLocalAddress, dial(host, port));
        try t.expectError(error.PublicNameOfLocalAddress, dialBlocking(host, port, 1000));
    }
    // The rule and the system must read the same text.
    try t.expectError(error.BadHost, dial("127.1\x00.local", port));
    try t.expectError(error.BadHost, dialBlocking("127.1\x00.local", port, 1000));
    var addrs: [max_addrs]Addr = undefined;
    try t.expectError(error.BadHost, resolveNumeric("8.8.8.8\x00.local", port, &addrs));
}

test "a UDP message stays on the boat" {
    const t = std.testing;
    for ([_][]const u8{ "127.0.0.1", "192.168.1.255", "255.255.255.255", "239.2.1.1", "224.0.0.251", "FF02::fb" }) |host| try t.expect(isLocalTarget(host));
    for ([_][]const u8{ "8.8.8.8", "224.0.1.1", "233.1.1.1", "2001:db8::1", "ff0e::1", "0.0.0.0", "" }) |host| try t.expect(!isLocalTarget(host));
}
