//! The kit of a plugin of Lookout Marine in Zig: `tk` is its panel, and `boat`
//! is the boat, the ships, the chart, and the network (../lookout.wit).
//!
//!   const kit = @import("kit");
//!   export fn app_init() void { ... }     // the panel opens

pub const tk = @import("tk.zig");
pub const boat = @import("lookout.zig");
/// The connections that a person keeps, such as the gateways of a boat
pub const Links = @import("links.zig").Links;

/// The words of a list that a function gave: `var w: kit.Words = .{ .rest = boat.settingItems(...) };`
pub const Words = struct {
    rest: []const u8,

    pub fn next(w: *Words) ?[]const u8 {
        if (w.rest.len < 4) return null;
        const n = @import("std").mem.readInt(u32, w.rest[0..4], .little);
        if (n > w.rest.len - 4) return null;
        defer w.rest = w.rest[4 + n ..];
        return w.rest[4..][0..n];
    }
};

/// The host calls this for each event. The number is the address of the function
/// that the plugin gave.
export fn app_event(callback: i32) void {
    const f: boat.Callback = @ptrFromInt(@as(usize, @intCast(callback)));
    f();
}
