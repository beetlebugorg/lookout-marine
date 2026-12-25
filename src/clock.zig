//! The clocks: the wall clock in milliseconds since the Unix epoch, and the
//! monotonic tick the frame loop measures itself against.
//!
//! Zig 0.16 has no `std.time.milliTimestamp`, so this reads the platform clock
//! directly. It lives here rather than in the plugin host because a build with
//! `-Dplugins=false` still stamps markers and still needs the time.

const std = @import("std");
const builtin = @import("builtin");

const win = struct {
    pub extern "kernel32" fn GetSystemTimeAsFileTime(ft: *[2]u32) callconv(.winapi) void;
    pub extern "kernel32" fn GetLocalTime(st: *[8]u16) callconv(.winapi) void;
    pub extern "kernel32" fn QueryPerformanceCounter(count: *i64) callconv(.winapi) c_int;
    pub extern "kernel32" fn QueryPerformanceFrequency(freq: *i64) callconv(.winapi) c_int;

    /// The monotonic tick, in microseconds. Windows has no clock_gettime —
    /// the MSVC CRT never declared one — so this is the performance counter.
    pub fn monotonicUs() i64 {
        var ctr: i64 = 0;
        var freq: i64 = 0;
        _ = QueryPerformanceCounter(&ctr);
        _ = QueryPerformanceFrequency(&freq);
        if (freq == 0) return 0;
        // Split the divide so a large counter x 1e6 cannot overflow i64.
        return @divTrunc(ctr, freq) * 1_000_000 + @divTrunc(@rem(ctr, freq) * 1_000_000, freq);
    }
};

/// The C `struct tm`. The nine fields are the same everywhere, and some systems
/// have more after them.
const Tm = extern struct {
    sec: c_int = 0,
    min: c_int = 0,
    hour: c_int = 0,
    day: c_int = 1,
    month: c_int = 0,
    years_since_1900: c_int = 70,
    week_day: c_int = 0,
    year_day: c_int = 0,
    is_dst: c_int = 0,
    rest: [4]usize = @splat(0),
};
extern "c" fn tzset() void;
extern "c" fn localtime_r(time: *const std.c.time_t, out: *Tm) ?*Tm;

/// A calendar day as `YYYYMMDD`.
pub const Day = [8]u8;

/// The minute of the last look at the time zone.
var zone_minute: std.atomic.Value(i64) = .init(-1);

/// The day of now in the time zone of the computer. Null when the platform
/// clock cannot be read.
pub fn localDay() ?Day {
    if (comptime builtin.os.tag == .windows) {
        // SYSTEMTIME: year, month, day of the week, day, and the time.
        var st: [8]u16 = @splat(0);
        win.GetLocalTime(&st);
        return day(st[0], st[1], st[3]);
    }
    const ms = wallMs();
    if (ms <= 0) return null;
    // A boat can cross into another zone while the program runs. That look can
    // read a file, and a frame asks for the day, so it is once each minute.
    const minute = @divFloor(ms, 60_000);
    if (zone_minute.swap(minute, .monotonic) != minute) tzset();
    const s: std.c.time_t = @intCast(@divFloor(ms, 1000));
    var tm: Tm = .{};
    if (localtime_r(&s, &tm) == null) return null;
    return day(tm.years_since_1900 + 1900, tm.month + 1, tm.day);
}

fn day(y: i64, m: i64, d: i64) ?Day {
    if (y < 1 or y > 9999 or m < 1 or m > 12 or d < 1 or d > 31) return null;
    var out: Day = undefined;
    const n: u64 = @intCast(y * 10_000 + m * 100 + d);
    _ = std.fmt.bufPrint(&out, "{d:0>8}", .{n}) catch return null;
    return out;
}

/// Milliseconds since 1970-01-01 UTC, or 0 when the platform clock cannot be
/// read. A `ts` on the plugin wire means this, and so does a marker's stamp.
pub fn wallMs() i64 {
    if (comptime builtin.os.tag == .windows) {
        // FILETIME counts 100 ns ticks from 1601-01-01. 11644473600 seconds
        // separate that epoch from the Unix one.
        var ft: [2]u32 = .{ 0, 0 };
        win.GetSystemTimeAsFileTime(&ft);
        const ticks = (@as(u64, ft[1]) << 32) | ft[0];
        return @intCast(@divTrunc(ticks, 10_000) -% 11_644_473_600_000);
    } else {
        var ts: std.c.timespec = undefined;
        if (std.c.clock_gettime(.REALTIME, &ts) != 0) return 0;
        return @as(i64, ts.sec) * 1000 + @divTrunc(@as(i64, ts.nsec), 1_000_000);
    }
}

/// Monotonic milliseconds from an arbitrary epoch. What every timer in the
/// core counts against: an animation, a fade, a backoff. Never the wall clock,
/// which steps when the system clock is set.
pub fn ticksMs() i64 {
    if (comptime builtin.os.tag == .windows) return @divTrunc(win.monotonicUs(), 1000);
    var ts: std.c.timespec = undefined;
    if (std.c.clock_gettime(.MONOTONIC, &ts) != 0) return 0;
    return @as(i64, ts.sec) * 1000 + @divTrunc(@as(i64, ts.nsec), 1_000_000);
}

/// Monotonic microseconds — frame-cost timing needs sub-ms resolution.
pub fn ticksUs() i64 {
    if (comptime builtin.os.tag == .windows) return win.monotonicUs();
    var ts: std.c.timespec = undefined;
    if (std.c.clock_gettime(.MONOTONIC, &ts) != 0) return 0;
    return @as(i64, ts.sec) * 1_000_000 + @divTrunc(@as(i64, ts.nsec), 1_000);
}

test "a day has eight digits, and what is no day is none" {
    const t = std.testing;
    try t.expectEqualStrings("20260301", &day(2026, 3, 1).?);
    try t.expectEqualStrings("20261231", &day(2026, 12, 31).?);
    try t.expectEqual(@as(?Day, null), day(2026, 13, 1));
    try t.expectEqual(@as(?Day, null), day(2026, 0, 1));
    try t.expectEqual(@as(?Day, null), day(0, 0, 0));
    try t.expect(localDay() != null);
}
