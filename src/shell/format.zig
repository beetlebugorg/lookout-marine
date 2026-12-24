//! The strings a mariner reads, and the text a mariner types.
//!
//! Positions, scales and scale bands, formatted and parsed. Exported through
//! lookout-shell.h.

const std = @import("std");

/// The longest string `fmtCoordDM` writes.
pub const coord_max = 24;
/// The longest string `fmtPosition` writes: two coordinates and a space.
pub const position_max = coord_max * 2 + 1;
/// The longest string `fmtScale` writes.
pub const scale_max = 24;

/// Degrees and decimal minutes with a hemisphere: `38°58.580'N`. The longitude
/// has three degree digits, so a pair keeps its column width.
///
/// Decimal minutes is the unit a mariner works in. A GPS and a chartplotter
/// show it, the deck log records it, and it goes over the radio. One minute of
/// latitude is one nautical mile, so a decimal minute reads as a distance.
/// Three decimals is about 1.9 m, finer than any chart's own accuracy.
pub fn fmtCoordDM(buf: []u8, value: f64, is_lat: bool) []const u8 {
    // A value that is not finite has no position to print. The result is
    // empty, the same as a readout with no fix.
    if (!std.math.isFinite(value) or @abs(value) > 1_000_000) return buf[0..0];

    const hemi: []const u8 = if (is_lat)
        (if (value >= 0) "N" else "S")
    else
        (if (value >= 0) "E" else "W");
    const a = @abs(value);
    var deg: u64 = @intFromFloat(a);
    var mins = (a - @as(f64, @floatFromInt(deg))) * 60;
    // Carry the rounding. 59.9996' prints as 60.000', which is the next degree.
    if (@round(mins * 1000) >= 60_000) {
        mins = 0;
        deg += 1;
    }
    const out = if (is_lat)
        std.fmt.bufPrint(buf, "{d:0>2}°{d:0>6.3}'{s}", .{ deg, mins, hemi })
    else
        std.fmt.bufPrint(buf, "{d:0>3}°{d:0>6.3}'{s}", .{ deg, mins, hemi });
    return out catch buf[0..0];
}

/// A full position: `38°58.580'N 076°28.920'W`. Latitude first, as every
/// chartplotter writes it.
pub fn fmtPosition(buf: []u8, lat: f64, lon: f64) []const u8 {
    var lat_buf: [coord_max]u8 = undefined;
    var lon_buf: [coord_max]u8 = undefined;
    const la = fmtCoordDM(&lat_buf, lat, true);
    const lo = fmtCoordDM(&lon_buf, lon, false);
    if (la.len == 0 or lo.len == 0) return buf[0..0];
    return std.fmt.bufPrint(buf, "{s} {s}", .{ la, lo }) catch buf[0..0];
}

/// The full scale with group separators: `1:13,267`. A denominator of zero or
/// less prints `1:—`.
///
/// The separator is a comma, independent of locale.
pub fn fmtScale(buf: []u8, denominator: f64) []const u8 {
    if (!(denominator > 0) or !(denominator < 1e15))
        return std.fmt.bufPrint(buf, "1:—", .{}) catch buf[0..0];

    var plain: [24]u8 = undefined;
    const digits = std.fmt.bufPrint(&plain, "{d}", .{@as(u64, @intFromFloat(@round(denominator)))}) catch return buf[0..0];
    if (buf.len < 2 + digits.len + digits.len / 3) return buf[0..0];
    var n: usize = 0;
    buf[n] = '1';
    n += 1;
    buf[n] = ':';
    n += 1;
    for (digits, 0..) |c, i| {
        if (i > 0 and (digits.len - i) % 3 == 0) {
            buf[n] = ',';
            n += 1;
        }
        buf[n] = c;
        n += 1;
    }
    return buf[0..n];
}

/// The usage bands S-57 numbers 1 to 6, in the words the readouts use.
pub fn bandName(band: u8) [:0]const u8 {
    return switch (band) {
        1 => "Overview",
        2 => "General",
        3 => "Coastal",
        4 => "Approach",
        5 => "Harbor",
        6 => "Berthing",
        else => "Unknown",
    };
}

/// The S-52 navigational purpose band for a display scale. A band is named from
/// the denominator BELOW its ceiling.
pub fn bandForDenominator(denominator: f64) [:0]const u8 {
    if (!(denominator >= 0.001)) return "—";
    if (denominator < 5_000) return "Berthing";
    if (denominator < 25_000) return "Harbor";
    if (denominator < 75_000) return "Approach";
    if (denominator < 300_000) return "Coastal";
    if (denominator < 1_500_000) return "General";
    return "Overview";
}

/// A scale as a zoom delta. At one latitude the denominator is
/// C·cos(lat)/2^zoom, so the engine's own zoom does the work and keeps its
/// limits and its easing. Returns 0 when either denominator is zero or less.
pub fn zoomDeltaForScale(current: f64, wanted: f64) f64 {
    if (!(current > 0) or !(wanted > 0)) return 0;
    return std.math.log2(current / wanted);
}

/// A position the mariner typed.
pub const Position = struct { lat: f64, lon: f64 };

/// Reads a latitude and a longitude: a decimal pair ("38.98, -76.48"), or
/// degrees with hemispheres ("38°58.8'N 076°29.0'W", "38-58.5N 76-29W",
/// "N38 58 30, W76 29"). The letters may be words, and either half may lead.
///
/// It reads the whole text or none of it. A part that it skipped would make a
/// place out of the rest, and a wrong place is worse than no answer.
pub fn parsePosition(raw: []const u8) ?Position {
    var i: usize = 0;
    const first = parseHalf(raw, &i) orelse return null;
    if (i < raw.len and std.mem.findScalar(u8, ",;/", raw[i]) != null) i += 1;
    const second = parseHalf(raw, &i) orelse return null;
    if (i != raw.len) return null;
    // In "N38 20 16 27 W" nothing says whether 16 is a second or a degree.
    if (first.axis != .none and second.axis != .none and first.leads != second.leads) return null;
    // Latitude first in a pair with no letters
    if (first.axis == .none and second.axis == .none) return inRange(first.value, second.value);
    if (first.axis == .lat and second.axis == .lon) return inRange(first.value, second.value);
    if (first.axis == .lon and second.axis == .lat) return inRange(second.value, first.value);
    return null;
}

/// A parsed pair as a position, or null when it is not one.
///
/// The two axes differ. Latitude ends at the poles, so 91 is not a place and
/// there is nothing to do with it but refuse it. Longitude is an angle about
/// the spin axis and repeats every 360 degrees, so 181 East is a place: it is
/// 179 West, and it arrives from a plotter that counts past the antimeridian.
/// It is wrapped rather than refused.
fn inRange(lat: f64, lon: f64) ?Position {
    if (!(lat >= -90 and lat <= 90)) return null;
    // Past one full turn it is a slip of the finger.
    if (!(@abs(lon) <= 360)) return null;
    return .{ .lat = lat, .lon = wrapLon(lon) };
}

/// A longitude into [-180, 180]. Both ends name the antimeridian, so a value
/// already at either end keeps the sign the mariner typed.
fn wrapLon(lon: f64) f64 {
    if (lon >= -180 and lon <= 180) return lon;
    const shifted = @mod(lon + 180, 360);
    return if (shifted <= 0) shifted + 180 else shifted - 180;
}

const Half = struct { value: f64, axis: enum { none, lat, lon }, leads: bool = false };

/// The marks after the degrees, the minutes and the seconds
const part_marks = [3][]const []const u8{ &.{ "°", "º" }, &.{ "'", "′", "’" }, &.{ "\"", "″", "”", "''", "′′", "’’" } };

/// "deg [min [sec]]" with a hemisphere before or after it, or one signed number.
/// `at` ends past the spaces behind it.
fn parseHalf(s: []const u8, at: *usize) ?Half {
    var i = skipSpace(s, at.*);
    var letter = hemisphere(s, &i);
    const leads = letter != 0;
    const negative = skipAny(s, &i, &.{ "-", "\u{2212}" });
    const signed = negative or skipAny(s, &i, &.{"+"});

    var value: f64 = 0;
    var parts: usize = 0;
    for (part_marks, [_]f64{ 1, 60, 3600 }) |marks, unit| {
        const n = number(s, i) orelse break;
        if (parts > 0 and n.value >= 60) return null;
        value += n.value / unit;
        parts += 1;
        const point = std.mem.findScalar(u8, s[i..n.end], '.');
        const fraction = point != null;
        // A GPS writes "0058.3N" for 0 degrees and 58.3 minutes. No degree has
        // four digits, and no minute or second has three.
        if ((point orelse n.end - i) > @as(usize, if (parts == 1) 3 else 2)) return null;
        i = skipSpace(s, n.end);
        if (skipAny(s, &i, marks)) {
            i = skipSpace(s, i);
        } else if (!fraction and i + 1 < s.len and i == n.end and s[i] == '-' and std.ascii.isDigit(s[i + 1])) {
            // "38-58.5N" is a common way to write it.
            i += 1;
        }
        // Only the last part has a fraction.
        if (fraction) break;
    }
    if (!leads) letter = hemisphere(s, &i);
    at.* = i;
    if (parts == 0) return null;
    if (letter == 0) {
        // "38 58" with no letter is a half or a pair.
        if (parts > 1) return null;
        return .{ .value = if (negative) -value else value, .axis = .none };
    }
    if (signed) return null;
    return .{
        .value = if (letter == 's' or letter == 'w') -value else value,
        .axis = if (letter == 'n' or letter == 's') .lat else .lon,
        .leads = leads,
    };
}

/// The first letter of a hemisphere, alone or as a word, or 0.
fn hemisphere(s: []const u8, at: *usize) u8 {
    var end = at.*;
    while (end < s.len and std.ascii.isAlphabetic(s[end])) end += 1;
    const word = s[at.*..end];
    for ([_][]const u8{ "north", "south", "east", "west" }) |name| {
        if (!std.ascii.eqlIgnoreCase(word, name) and !std.ascii.eqlIgnoreCase(word, name[0..1])) continue;
        at.* = skipSpace(s, end);
        return name[0];
    }
    return 0;
}

fn skipAny(s: []const u8, at: *usize, marks: []const []const u8) bool {
    for (marks) |mark| {
        if (!std.mem.startsWith(u8, s[at.*..], mark)) continue;
        at.* += mark.len;
        return true;
    }
    return false;
}

const Number = struct { value: f64, end: usize };

/// Digits, with an optional fractional part
fn number(s: []const u8, start: usize) ?Number {
    var i = start;
    while (i < s.len and std.ascii.isDigit(s[i])) i += 1;
    if (i == start) return null;
    if (i + 1 < s.len and s[i] == '.' and std.ascii.isDigit(s[i + 1])) {
        i += 1;
        while (i < s.len and std.ascii.isDigit(s[i])) i += 1;
    }
    const value = std.fmt.parseFloat(f64, s[start..i]) catch return null;
    return .{ .value = value, .end = i };
}

fn skipSpace(s: []const u8, i: usize) usize {
    var j = i;
    while (j < s.len and std.ascii.isWhitespace(s[j])) j += 1;
    return j;
}

/// The scale parser. It accepts "25000", "25,000", "1:25000", "25k" and
/// "1:2.5M".
pub fn parseScale(raw: []const u8) ?f64 {
    var s = std.mem.trim(u8, raw, " \t");
    if (std.mem.findScalar(u8, s, ':')) |colon| {
        if (!std.mem.eql(u8, std.mem.trim(u8, s[0..colon], " \t"), "1")) return null;
        s = std.mem.trim(u8, s[colon + 1 ..], " \t");
    }

    var lowered: [64]u8 = undefined;
    var n: usize = 0;
    for (s, 0..) |c, i| {
        if (c == ',' or std.ascii.isWhitespace(c)) {
            // Three digits follow, so "1,25k" and "1 25000" are no scale.
            const rest = s[i + 1 ..];
            var digits: usize = 0;
            while (digits < rest.len and std.ascii.isDigit(rest[digits])) digits += 1;
            if (digits != 3 and !(c != ',' and digits == 0)) return null;
            continue;
        }
        if (n == lowered.len) return null;
        lowered[n] = std.ascii.toLower(c);
        n += 1;
    }
    var body = lowered[0..n];

    var multiplier: f64 = 1;
    if (body.len > 0 and body[body.len - 1] == 'k') {
        multiplier = 1_000;
        body = body[0 .. body.len - 1];
    } else if (body.len > 0 and body[body.len - 1] == 'm') {
        multiplier = 1_000_000;
        body = body[0 .. body.len - 1];
    }

    const value = std.fmt.parseFloat(f64, body) catch return null;
    if (!std.math.isFinite(value)) return null;
    const denominator = value * multiplier;
    // A value outside this range is not a chart scale.
    if (!(denominator >= 100) or !(denominator <= 100_000_000)) return null;
    return denominator;
}

// ---- compact readouts ----------------------------------------------------------

/// The longest string `fmtScaleCompact` writes.
pub const scale_compact_max = scale_max;

/// The scale at the width a phone has for it: `1:4.80M` from 1,000,000 up, the
/// full scale below that. Three significant figures.
pub fn fmtScaleCompact(buf: []u8, denominator: f64) []const u8 {
    if (!(denominator >= 1_000_000) or !(denominator < 1e15)) return fmtScale(buf, denominator);
    const millions = denominator / 1_000_000;
    // Three significant figures. A value that rounds up to the next decade
    // has one decimal fewer: 9.996 is 10.0, and 99.96 is 100.
    const decimals: u8 = if (@round(millions * 100) < 1000) 2 else if (@round(millions * 10) < 1000) 1 else 0;
    var num: [24]u8 = undefined;
    const text = fmtDecimal(&num, millions, decimals, .{ .trim = false, .group = true });
    return std.fmt.bufPrint(buf, "1:{s}M", .{text}) catch buf[0..0];
}

/// Degrees and minutes to two decimals, `38°58.58'N`: about two metres, inside
/// any GPS fix. The third decimal is what a phone's row runs out of room for.
pub fn fmtCoordDMCompact(buf: []u8, value: f64, is_lat: bool) []const u8 {
    if (!std.math.isFinite(value) or @abs(value) > 1_000_000) return buf[0..0];
    const hemi: []const u8 = if (is_lat)
        (if (value >= 0) "N" else "S")
    else
        (if (value >= 0) "E" else "W");
    const a = @abs(value);
    var deg: u64 = @intFromFloat(a);
    var mins = (a - @as(f64, @floatFromInt(deg))) * 60;
    if (@round(mins * 100) >= 6_000) {
        mins = 0;
        deg += 1;
    }
    const out = if (is_lat)
        std.fmt.bufPrint(buf, "{d:0>2}°{d:0>5.2}'{s}", .{ deg, mins, hemi })
    else
        std.fmt.bufPrint(buf, "{d:0>3}°{d:0>5.2}'{s}", .{ deg, mins, hemi });
    return out catch buf[0..0];
}

/// A full position at two decimals of minutes: `38°58.58'N 076°28.92'W`.
pub fn fmtPositionCompact(buf: []u8, lat: f64, lon: f64) []const u8 {
    var lat_buf: [coord_max]u8 = undefined;
    var lon_buf: [coord_max]u8 = undefined;
    const la = fmtCoordDMCompact(&lat_buf, lat, true);
    const lo = fmtCoordDMCompact(&lon_buf, lon, false);
    if (la.len == 0 or lo.len == 0) return buf[0..0];
    return std.fmt.bufPrint(buf, "{s} {s}", .{ la, lo }) catch buf[0..0];
}

// ---- sizes, counts, times and depths ----------------------------------------

const Decimal = struct {
    /// Drop trailing zeros, and the point with them.
    trim: bool,
    /// Group the whole part in threes with a comma.
    group: bool,
};

/// A non-negative value to `decimals` places, rounded half away from zero.
fn fmtDecimal(buf: []u8, value: f64, decimals: u8, opt: Decimal) []const u8 {
    if (!std.math.isFinite(value) or value < 0 or value >= 1e15) return buf[0..0];
    const scale = std.math.pow(f64, 10, @floatFromInt(decimals));
    const scaled: u64 = @intFromFloat(@round(value * scale));
    const unit: u64 = @intFromFloat(scale);
    var whole_buf: [32]u8 = undefined;
    const whole = if (opt.group)
        fmtGrouped(&whole_buf, scaled / unit)
    else
        std.fmt.bufPrint(&whole_buf, "{d}", .{scaled / unit}) catch return buf[0..0];
    if (decimals == 0) return std.fmt.bufPrint(buf, "{s}", .{whole}) catch buf[0..0];

    var frac_buf: [16]u8 = undefined;
    var frac: []const u8 = std.fmt.bufPrint(&frac_buf, "{d:0>[1]}", .{ scaled % unit, decimals }) catch return buf[0..0];
    if (opt.trim) frac = std.mem.trimEnd(u8, frac, "0");
    if (frac.len == 0) return std.fmt.bufPrint(buf, "{s}", .{whole}) catch buf[0..0];
    return std.fmt.bufPrint(buf, "{s}.{s}", .{ whole, frac }) catch buf[0..0];
}

/// A whole number with a comma between each group of three: `12,345`.
fn fmtGrouped(buf: []u8, n: u64) []const u8 {
    var plain: [24]u8 = undefined;
    const digits = std.fmt.bufPrint(&plain, "{d}", .{n}) catch return buf[0..0];
    if (buf.len < digits.len + digits.len / 3) return buf[0..0];
    var at: usize = 0;
    for (digits, 0..) |c, i| {
        if (i > 0 and (digits.len - i) % 3 == 0) {
            buf[at] = ',';
            at += 1;
        }
        buf[at] = c;
        at += 1;
    }
    return buf[0..at];
}

/// The longest string `fmtCount` writes.
pub const count_max = 32;

/// A count with a comma between each group of three: `7,214`. The separator is
/// a comma, independent of locale.
pub fn fmtCount(buf: []u8, n: u64) []const u8 {
    return fmtGrouped(buf, n);
}

/// The longest string `fmtBytes` writes.
pub const bytes_max = 32;

/// A size, a thousand to the megabyte as NOAA states a download: `226.5 MB`
/// below a gigabyte, `1.23 GB` from there. One decimal of a megabyte and two
/// of a gigabyte, with trailing zeros dropped.
pub fn fmtBytes(buf: []u8, bytes: u64) []const u8 {
    const b: f64 = @floatFromInt(bytes);
    const opt: Decimal = .{ .trim = true, .group = true };
    var num: [32]u8 = undefined;
    // 999.96 MB rounds to 1,000 MB, so it shows in gigabytes.
    if (@round(b / 1e5) < 10_000) {
        const text = fmtDecimal(&num, b / 1e6, 1, opt);
        return std.fmt.bufPrint(buf, "{s} MB", .{text}) catch buf[0..0];
    }
    const text = fmtDecimal(&num, b / 1e9, 2, opt);
    return std.fmt.bufPrint(buf, "{s} GB", .{text}) catch buf[0..0];
}

/// The two ways a time is said.
pub const DurationStyle = enum(c_int) {
    /// A countdown on a running job: "about 3 min left".
    left = 0,
    /// An estimate before a job starts: "about 3 minutes".
    about = 1,
};

/// The longest string `fmtDuration` writes.
pub const duration_max = 48;

/// About how long, to the minute under an hour and to a tenth of an hour past
/// it. Under a minute reads as that.
pub fn fmtDuration(buf: []u8, seconds: f64, style: DurationStyle) []const u8 {
    if (!std.math.isFinite(seconds) or seconds < 0 or seconds > 1e12) return buf[0..0];
    const left = style == .left;
    if (seconds < 60) {
        return std.fmt.bufPrint(buf, "{s}", .{if (left) "under a minute left" else "under a minute"}) catch buf[0..0];
    }
    if (seconds < 3600) {
        const minutes: u64 = @intFromFloat(@round(seconds / 60));
        if (left) return std.fmt.bufPrint(buf, "about {d} min left", .{minutes}) catch buf[0..0];
        if (minutes <= 1) return std.fmt.bufPrint(buf, "about a minute", .{}) catch buf[0..0];
        return std.fmt.bufPrint(buf, "about {d} minutes", .{minutes}) catch buf[0..0];
    }
    var num: [32]u8 = undefined;
    const hours = fmtDecimal(&num, seconds / 3600, 1, .{ .trim = false, .group = true });
    return std.fmt.bufPrint(buf, "about {s} {s}", .{ hours, if (left) "h left" else "hours" }) catch buf[0..0];
}

/// The longest string `fmtDepth` writes.
pub const depth_max = 32;

/// A depth in the unit on screen, to a tenth with a whole number shown whole:
/// `5 m`, `1.8 m`, `12 ft`. `metres` is the depth; `feet` picks the unit, and
/// `bare` leaves the unit off.
pub fn fmtDepth(buf: []u8, metres: f64, feet: bool, bare: bool) []const u8 {
    if (!std.math.isFinite(metres) or @abs(metres) > 1e9) return buf[0..0];
    const v = if (feet) metres / 0.3048 else metres;
    var num: [32]u8 = undefined;
    const text = fmtDecimal(&num, @abs(v), 1, .{ .trim = true, .group = false });
    // A depth that rounds to zero has no sign.
    const sign: []const u8 = if (v < 0 and @round(@abs(v) * 10) > 0) "-" else "";
    if (bare) return std.fmt.bufPrint(buf, "{s}{s}", .{ sign, text }) catch buf[0..0];
    return std.fmt.bufPrint(buf, "{s}{s} {s}", .{ sign, text, if (feet) "ft" else "m" }) catch buf[0..0];
}

// ---- tests ------------------------------------------------------------------

const t = std.testing;

fn dm(buf: []u8, value: f64, is_lat: bool) []const u8 {
    return fmtCoordDM(buf, value, is_lat);
}

test "a latitude shows its hemisphere" {
    var b: [coord_max]u8 = undefined;
    try t.expectEqualStrings("38°58.578'N", dm(&b, 38.9763, true));
    try t.expectEqualStrings("38°58.578'S", dm(&b, -38.9763, true));
}

test "a longitude shows its hemisphere" {
    var b: [coord_max]u8 = undefined;
    try t.expectEqualStrings("076°28.920'W", dm(&b, -76.482, false));
    try t.expectEqualStrings("076°28.920'E", dm(&b, 76.482, false));
}

test "zero is north and east" {
    // A boat on the equator or the prime meridian reads as north and east.
    var b: [coord_max]u8 = undefined;
    try t.expectEqualStrings("00°00.000'N", dm(&b, 0, true));
    try t.expectEqualStrings("000°00.000'E", dm(&b, 0, false));
}

test "a longitude keeps three degree digits" {
    var b: [coord_max]u8 = undefined;
    try t.expectEqualStrings("009°30.000'E", dm(&b, 9.5, false));
    try t.expectEqualStrings("179°30.000'E", dm(&b, 179.5, false));
}

test "a latitude keeps two degree digits" {
    var b: [coord_max]u8 = undefined;
    try t.expectEqualStrings("09°30.000'N", dm(&b, 9.5, true));
}

test "the rounding carries into the degree" {
    // 59.9996' rounds to 60.000', a whole degree on. Printed as
    // 38°60.000'N it is a position no chart has.
    var b: [coord_max]u8 = undefined;
    try t.expectEqualStrings("39°00.000'N", dm(&b, 38 + 59.9996 / 60.0, true));
    try t.expectEqualStrings("077°00.000'W", dm(&b, -(76 + 59.9996 / 60.0), false));
}

test "just under the carry stays in the degree" {
    var b: [coord_max]u8 = undefined;
    try t.expectEqualStrings("38°59.999'N", dm(&b, 38 + 59.9994 / 60.0, true));
}

test "minutes keep three decimals" {
    var b: [coord_max]u8 = undefined;
    try t.expectEqualStrings("38°30.000'N", dm(&b, 38.5, true));
}

test "a position is latitude then longitude" {
    var b: [position_max]u8 = undefined;
    try t.expectEqualStrings("38°58.578'N 076°28.920'W", fmtPosition(&b, 38.9763, -76.482));
}

test "a position with no fix has no string" {
    var b: [position_max]u8 = undefined;
    try t.expectEqualStrings("", fmtPosition(&b, std.math.nan(f64), -76.482));
    try t.expectEqualStrings("", fmtPosition(&b, 38.9763, std.math.inf(f64)));
}

test "an absent scale is a dash" {
    var b: [scale_max]u8 = undefined;
    try t.expectEqualStrings("1:—", fmtScale(&b, 0));
    try t.expectEqualStrings("1:—", fmtScale(&b, -1));
}

test "the scale is grouped" {
    var b: [scale_max]u8 = undefined;
    try t.expectEqualStrings("1:13,267", fmtScale(&b, 13267.4));
    try t.expectEqualStrings("1:1,500,000", fmtScale(&b, 1_500_000));
}

test "a short scale has no separator" {
    var b: [scale_max]u8 = undefined;
    try t.expectEqualStrings("1:500", fmtScale(&b, 500));
}

test "the scale rounds rather than truncating" {
    var b: [scale_max]u8 = undefined;
    try t.expectEqualStrings("1:500", fmtScale(&b, 499.6));
}

test "every band boundary" {
    // The S-52 navigational purpose bands, at each boundary.
    try t.expectEqualStrings("—", bandForDenominator(0));
    try t.expectEqualStrings("—", bandForDenominator(0.0009));
    try t.expectEqualStrings("Berthing", bandForDenominator(0.001));
    try t.expectEqualStrings("Berthing", bandForDenominator(4_999));
    try t.expectEqualStrings("Harbor", bandForDenominator(5_000));
    try t.expectEqualStrings("Harbor", bandForDenominator(24_999));
    try t.expectEqualStrings("Approach", bandForDenominator(25_000));
    try t.expectEqualStrings("Approach", bandForDenominator(74_999));
    try t.expectEqualStrings("Coastal", bandForDenominator(75_000));
    try t.expectEqualStrings("Coastal", bandForDenominator(299_999));
    try t.expectEqualStrings("General", bandForDenominator(300_000));
    try t.expectEqualStrings("General", bandForDenominator(1_499_999));
    try t.expectEqualStrings("Overview", bandForDenominator(1_500_000));
    try t.expectEqualStrings("Overview", bandForDenominator(50_000_000));
}

test "the usage bands are numbered from the overview" {
    try t.expectEqualStrings("Overview", bandName(1));
    try t.expectEqualStrings("General", bandName(2));
    try t.expectEqualStrings("Coastal", bandName(3));
    try t.expectEqualStrings("Approach", bandName(4));
    try t.expectEqualStrings("Harbor", bandName(5));
    try t.expectEqualStrings("Berthing", bandName(6));
    try t.expectEqualStrings("Unknown", bandName(0));
    try t.expectEqualStrings("Unknown", bandName(7));
}

test "a position that can be read in two ways is refused" {
    for ([_][]const u8{
        "0058.3N 00127.7W", "0030N 00115W",     "N38 20 16 27 W",
        "N38-20-16-27W",    "38 0036 N 76 W",   "N38,5W",
        "38 20 N W 76 27",  "3858.3N 07627.7W",
    }) |s| try t.expect(parsePosition(s) == null);
    try expectPosition("38°58'30''N 76°27'42''W", 38.975, -(76 + 27.0 / 60.0 + 42.0 / 3600.0));
    try expectPosition("38°58′30′′N 76°27’42’’W", 38.975, -(76 + 27.0 / 60.0 + 42.0 / 3600.0));
}

fn expectPosition(raw: []const u8, lat: f64, lon: f64) !void {
    const got = parsePosition(raw) orelse return error.DidNotParse;
    try t.expectApproxEqAbs(lat, got.lat, 1e-9);
    try t.expectApproxEqAbs(lon, got.lon, 1e-9);
}

test "a decimal pair" {
    try expectPosition("38.98, -76.48", 38.98, -76.48);
    try expectPosition("38.98 -76.48", 38.98, -76.48);
    try expectPosition("  38.98 ,  -76.48  ", 38.98, -76.48);
}

test "the decimal pair is latitude first" {
    try expectPosition("0, 90", 0, 90);
}

test "degrees and decimal minutes with hemispheres" {
    try expectPosition("38°58.8'N 076°29.0'W", 38 + 58.8 / 60.0, -(76 + 29.0 / 60.0));
}

test "degrees, minutes and seconds" {
    try expectPosition("38 58 30 N, 76 29 W", 38 + 58.0 / 60.0 + 30.0 / 3600.0, -(76 + 29.0 / 60.0));
}

test "the hemisphere form may lead with longitude" {
    // A mariner writes what is in front of them.
    try expectPosition("076°29.0'W 38°58.8'N", 38 + 58.8 / 60.0, -(76 + 29.0 / 60.0));
}

test "one half of a position is not a position" {
    try t.expect(parsePosition("38°58.8'N") == null);
    try t.expect(parsePosition("38.98") == null);
}

test "a latitude past the pole is refused" {
    try t.expect(parsePosition("91, 0") == null);
    try t.expect(parsePosition("-91, 0") == null);
    // The hemisphere form has the same rule.
    try t.expect(parsePosition("91\u{00B0}N 0\u{00B0}E") == null);
    try t.expect(parsePosition("90\u{00B0}N 0\u{00B0}E") != null);
}

test "a longitude past the antimeridian wraps" {
    // 181 East is 179 West. Longitude repeats every 360 degrees.
    try t.expectApproxEqAbs(@as(f64, -179), parsePosition("0, 181").?.lon, 1e-9);
    try t.expectApproxEqAbs(@as(f64, 179), parsePosition("0, -181").?.lon, 1e-9);
    try t.expectApproxEqAbs(@as(f64, -179), parsePosition("0\u{00B0}N 181\u{00B0}E").?.lon, 1e-9);
    // The antimeridian itself keeps its sign.
    try t.expectApproxEqAbs(@as(f64, 180), parsePosition("0, 180").?.lon, 1e-9);
    try t.expectApproxEqAbs(@as(f64, -180), parsePosition("0, -180").?.lon, 1e-9);
}

test "what is not a position" {
    try t.expect(parsePosition("") == null);
    try t.expect(parsePosition("   ") == null);
    try t.expect(parsePosition("Annapolis") == null);
}

test "each usual way to write a position" {
    const lat = 38 + 58.5 / 60.0;
    const lon = -(76 + 27.0 / 60.0);
    for ([_][]const u8{
        "38 58.5 N 76 27 W",  "38 58.5N76 27W",           "38-58.5N 76-27W",
        "38-58.5 N, 76-27 W", "N38 58.5, W76 27",         "N 38 58.5 W 76 27",
        "38.975N 76.45W",     "38 58 30 n / 76 27 w",
        "38º58.5’N 76º27’W",
        "38°58'30\"N 76°27'W",
        "+38.975 -76.45",     "38.975,\u{2212}76.45",
        "38.975° -76.45°",
        "38.975-76.45",       "38 58.5 north 76 27 west",
    }) |raw| {
        errdefer std.debug.print("{s}\n", .{raw});
        try expectPosition(raw, lat, lon);
    }
}

test "a position that is not clear is no position" {
    for ([_][]const u8{
        // With no letters, minutes and the other half look the same.
        "38 58.3 76 27.7",       "38 58.3, -76 27.7",        "38 58",
        // A comma in place of the dot
        "38,58.3 N 76,27.7 W",   "38 58,3 N 76 27,7 W",      "38,9717 -76,4617",
        // A sign and a letter
        "-38 58.3 N 76 27.7 W",  "38.97, 76.46 W",
        // No such minutes, and no such longitude
                  "38 75 N 76 27.7 W",
        "38 58 60 N 76 27 W",    "38 58.3 N 476 27.7 W",
        // More than a position
            "38.97, -76.46 abc",
        "38 58.3 N 76 27.7 W 5", "38 58.3 S 76 27.7 W 10 N", "38:58.3 N 76:27.7 W",
        "38.5 58.3 N 76 27.7 W", "38 58.3 N 76 27 .7 W",     "38 N 39 N",
    }) |raw| {
        errdefer std.debug.print("{s}\n", .{raw});
        try t.expect(parsePosition(raw) == null);
    }
}

test "a plain scale" {
    try t.expectEqual(@as(?f64, 25_000), parseScale("25000"));
}

test "group separators and spaces are ignored" {
    try t.expectEqual(@as(?f64, 25_000), parseScale("25,000"));
    try t.expectEqual(@as(?f64, 25_000), parseScale(" 25 000 "));
}

test "the ratio form" {
    // In "1:25000" the text before the colon is the 1.
    try t.expectEqual(@as(?f64, 25_000), parseScale("1:25000"));
    try t.expectEqual(@as(?f64, 25_000), parseScale("1:25k"));
}

test "the thousand and million suffixes" {
    try t.expectEqual(@as(?f64, 25_000), parseScale("25k"));
    try t.expectEqual(@as(?f64, 25_000), parseScale("25K"));
    try t.expectEqual(@as(?f64, 2_500_000), parseScale("1:2.5M"));
    try t.expectEqual(@as(?f64, 2_500_000), parseScale("2.5m"));
}

test "the scale sanity range" {
    // 1:5 is a floor plan.
    try t.expect(parseScale("1:5") == null);
    try t.expect(parseScale("99") == null);
    try t.expectEqual(@as(?f64, 100), parseScale("100"));
    try t.expectEqual(@as(?f64, 100_000_000), parseScale("100000000"));
    try t.expect(parseScale("100000001") == null);
}

test "what is not a scale" {
    for ([_][]const u8{ "1,25k", "1 25000", "1:25,00", "25.000", "2:25000", "1:1:500" }) |raw| {
        errdefer std.debug.print("{s}\n", .{raw});
        try t.expect(parseScale(raw) == null);
    }
    try t.expect(parseScale("") == null);
    try t.expect(parseScale("harbour") == null);
    try t.expect(parseScale("1:") == null);
    try t.expect(parseScale("k") == null);
}

test "a scale is a zoom delta" {
    try t.expectApproxEqAbs(@as(f64, 1), zoomDeltaForScale(50_000, 25_000), 1e-12);
    try t.expectApproxEqAbs(@as(f64, -1), zoomDeltaForScale(25_000, 50_000), 1e-12);
    try t.expectApproxEqAbs(@as(f64, 0), zoomDeltaForScale(25_000, 25_000), 1e-12);
    try t.expectApproxEqAbs(@as(f64, 2), zoomDeltaForScale(100_000, 25_000), 1e-12);
    try t.expectApproxEqAbs(@log2(13_267.0 / 5_000.0), zoomDeltaForScale(13_267, 5_000), 1e-12);
}

test "a zoom delta with no scale to move from" {
    try t.expectEqual(@as(f64, 0), zoomDeltaForScale(0, 25_000));
    try t.expectEqual(@as(f64, 0), zoomDeltaForScale(25_000, 0));
}

test "the compact scale is the full scale below a million" {
    var a: [scale_max]u8 = undefined;
    var b: [scale_max]u8 = undefined;
    try t.expectEqualStrings(fmtScale(&a, 13267.4), fmtScaleCompact(&b, 13267.4));
    try t.expectEqualStrings(fmtScale(&a, 999_999), fmtScaleCompact(&b, 999_999));
    try t.expectEqualStrings("1:—", fmtScaleCompact(&b, 0));
}

test "the compact scale reads in millions to three significant figures" {
    var b: [scale_max]u8 = undefined;
    try t.expectEqualStrings("1:4.80M", fmtScaleCompact(&b, 4_802_073));
    try t.expectEqualStrings("1:1.00M", fmtScaleCompact(&b, 1_000_000));
    try t.expectEqualStrings("1:12.3M", fmtScaleCompact(&b, 12_345_678));
    try t.expectEqualStrings("1:123M", fmtScaleCompact(&b, 123_400_000));
    // Rounding up to the next decade drops a decimal.
    try t.expectEqualStrings("1:10.0M", fmtScaleCompact(&b, 9_996_000));
    try t.expectEqualStrings("1:100M", fmtScaleCompact(&b, 99_960_000));
    try t.expectEqualStrings("1:1,500M", fmtScaleCompact(&b, 1_500_000_000));
}

test "the compact position has two decimals of minutes" {
    var b: [position_max]u8 = undefined;
    try t.expectEqualStrings("38°58.58'N 076°28.92'W", fmtPositionCompact(&b, 38.9763, -76.482));
    try t.expectEqualStrings("33°52.13'S 151°12.56'E", fmtPositionCompact(&b, -33.8688, 151.2093));
    try t.expectEqualStrings("", fmtPositionCompact(&b, std.math.nan(f64), 0));
}

test "the compact position rounds a sixtieth minute up to the degree" {
    var b: [coord_max]u8 = undefined;
    try t.expectEqualStrings("39°00.00'N", fmtCoordDMCompact(&b, 38.999999, true));
    try t.expectEqualStrings("000°00.00'W", fmtCoordDMCompact(&b, -0.0000001, false));
}

test "a count is grouped in threes" {
    var b: [count_max]u8 = undefined;
    try t.expectEqualStrings("0", fmtCount(&b, 0));
    try t.expectEqualStrings("999", fmtCount(&b, 999));
    try t.expectEqualStrings("1,000", fmtCount(&b, 1000));
    try t.expectEqualStrings("7,214", fmtCount(&b, 7214));
    try t.expectEqualStrings("18,446,744,073,709,551,615", fmtCount(&b, std.math.maxInt(u64)));
}

test "a size below a gigabyte is in megabytes to a tenth" {
    var b: [bytes_max]u8 = undefined;
    try t.expectEqualStrings("0 MB", fmtBytes(&b, 0));
    try t.expectEqualStrings("0 MB", fmtBytes(&b, 40_000));
    try t.expectEqualStrings("0.5 MB", fmtBytes(&b, 499_999));
    try t.expectEqualStrings("1 MB", fmtBytes(&b, 1_000_000));
    try t.expectEqualStrings("1.2 MB", fmtBytes(&b, 1_234_567));
    try t.expectEqualStrings("12.3 MB", fmtBytes(&b, 12_345_678));
    try t.expectEqualStrings("226.5 MB", fmtBytes(&b, 226_500_000));
    try t.expectEqualStrings("999.9 MB", fmtBytes(&b, 999_949_999));
}

test "a size from a gigabyte is in gigabytes to a hundredth" {
    var b: [bytes_max]u8 = undefined;
    try t.expectEqualStrings("1 GB", fmtBytes(&b, 999_950_000));
    try t.expectEqualStrings("1 GB", fmtBytes(&b, 1_000_000_000));
    try t.expectEqualStrings("1.07 GB", fmtBytes(&b, 1_073_741_824));
    try t.expectEqualStrings("1.1 GB", fmtBytes(&b, 1_100_000_000));
    try t.expectEqualStrings("1.23 GB", fmtBytes(&b, 1_234_567_890));
    try t.expectEqualStrings("10 GB", fmtBytes(&b, 9_999_999_999));
    try t.expectEqualStrings("12.35 GB", fmtBytes(&b, 12_345_678_901));
    try t.expectEqualStrings("1,234.57 GB", fmtBytes(&b, 1_234_567_890_123));
}

test "a countdown in each unit" {
    var b: [duration_max]u8 = undefined;
    try t.expectEqualStrings("under a minute left", fmtDuration(&b, 3, .left));
    try t.expectEqualStrings("about 1 min left", fmtDuration(&b, 60, .left));
    try t.expectEqualStrings("about 3 min left", fmtDuration(&b, 200, .left));
    try t.expectEqualStrings("about 3.0 h left", fmtDuration(&b, 10_800, .left));
    try t.expectEqualStrings("about 2.5 h left", fmtDuration(&b, 9_000, .left));
}

test "an estimate in each unit" {
    var b: [duration_max]u8 = undefined;
    try t.expectEqualStrings("under a minute", fmtDuration(&b, 59.9, .about));
    try t.expectEqualStrings("about a minute", fmtDuration(&b, 60, .about));
    try t.expectEqualStrings("about a minute", fmtDuration(&b, 89, .about));
    try t.expectEqualStrings("about 2 minutes", fmtDuration(&b, 90, .about));
    try t.expectEqualStrings("about 1.5 hours", fmtDuration(&b, 5_400, .about));
}

test "a time that is not one has no string" {
    var b: [duration_max]u8 = undefined;
    try t.expectEqualStrings("", fmtDuration(&b, -1, .left));
    try t.expectEqualStrings("", fmtDuration(&b, std.math.inf(f64), .about));
}

test "a depth reads with its unit and no trailing zero" {
    var b: [depth_max]u8 = undefined;
    try t.expectEqualStrings("5 m", fmtDepth(&b, 5, false, false));
    try t.expectEqualStrings("1.8 m", fmtDepth(&b, 1.75, false, false));
    try t.expectEqualStrings("0.3 m", fmtDepth(&b, 0.3, false, false));
    try t.expectEqualStrings("12 ft", fmtDepth(&b, 12 * 0.3048, true, false));
    try t.expectEqualStrings("5.5 ft", fmtDepth(&b, 5.5 * 0.3048, true, false));
    try t.expectEqualStrings("5.6", fmtDepth(&b, 1.7, true, true));
    try t.expectEqualStrings("6", fmtDepth(&b, 5.96, false, true));
    try t.expectEqualStrings("-2 m", fmtDepth(&b, -2, false, false));
    try t.expectEqualStrings("0 m", fmtDepth(&b, -0.01, false, false));
    try t.expectEqualStrings("", fmtDepth(&b, std.math.nan(f64), false, false));
}
