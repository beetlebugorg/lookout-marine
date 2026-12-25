//! Sets a variable of this process, for the tests of the plugin host and for
//! lookout-plugin-dev. The product only reads its environment.
//!
//! `std.c.getenv` reads what the C library keeps, so the C library must write it
//! too. Windows has `_putenv_s` there, and no `setenv`.

const std = @import("std");
const windows = @import("builtin").os.tag == .windows;

const c = struct {
    extern "c" fn setenv(name: [*:0]const u8, value: [*:0]const u8, overwrite: c_int) c_int;
    extern "c" fn unsetenv(name: [*:0]const u8) c_int;
    extern "c" fn _putenv_s(name: [*:0]const u8, value: [*:0]const u8) c_int;
};

/// `value` must not be empty: Windows takes an empty value as "remove it".
pub fn set(name: [*:0]const u8, value: [*:0]const u8) void {
    std.debug.assert(value[0] != 0);
    _ = if (windows) c._putenv_s(name, value) else c.setenv(name, value, 1);
}

pub fn unset(name: [*:0]const u8) void {
    _ = if (windows) c._putenv_s(name, "") else c.unsetenv(name);
}

test "a variable is there after set, and gone after unset" {
    const name = "LOOKOUT_ENVIRON_TEST";
    set(name, "one");
    set(name, "two");
    try std.testing.expectEqualStrings("two", std.mem.span(std.c.getenv(name).?));
    unset(name);
    try std.testing.expect(std.c.getenv(name) == null);
}
