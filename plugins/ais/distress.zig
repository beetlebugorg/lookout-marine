//! A beacon that somebody in need switched on. The number says what it is, ITU-R
//! M.585. It has a symbol of its own on the chart, and no setting hides it.

const std = @import("std");

/// What the number says, or null for each other station. The app has the same words
/// in ztk/app/boat/tables.tcl.
pub fn kind(mmsi: u32) ?[]const u8 {
    return switch (mmsi / 1_000_000) {
        970 => "Rescue transmitter",
        972 => "Person in the water",
        974 => "Emergency beacon",
        else => null,
    };
}

/// The words for the chart, the list, and the alarm. A beacon that somebody only
/// tests says so. Null for each other station.
pub fn called(mmsi: u32, under_test: ?bool) ?[]const u8 {
    if (!(under_test orelse false)) return kind(mmsi);
    return switch (mmsi / 1_000_000) {
        970 => "Rescue transmitter, only a test",
        972 => "Person in the water, only a test",
        974 => "Emergency beacon, only a test",
        else => null,
    };
}

test "a beacon that somebody tests says so, and one that says nothing is a true call" {
    const t = std.testing;
    try t.expectEqualStrings("Person in the water, only a test", called(972_899_001, true).?);
    try t.expectEqualStrings("Person in the water", called(972_899_001, false).?);
    try t.expectEqualStrings("Person in the water", called(972_899_001, null).?);
    try t.expectEqual(null, called(899_000_972, true));
}

test "the number of a beacon says what it is" {
    const t = std.testing;
    try t.expectEqualStrings("Person in the water", kind(972_899_001).?);
    try t.expect(kind(970_899_001) != null and kind(974_899_001) != null);
    // A ship of the country 972 does not exist, and an aid begins with 99.
    try t.expectEqual(null, kind(899_000_972));
    try t.expectEqual(null, kind(997_200_001));
}
