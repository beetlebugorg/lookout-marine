//! The kit of a plugin of Lookout Marine in Zig: `tk` is its panel, and `boat`
//! is the boat, the ships, the chart, and the network (../lookout.wit).
//!
//!   const kit = @import("kit");
//!   export fn app_init() void { ... }     // the panel opens

pub const tk = @import("tk.zig");
pub const boat = @import("lookout.zig");

/// The host calls this for each event. The number is the address of the function
/// that the plugin gave.
export fn app_event(callback: i32) void {
    const f: boat.Callback = @ptrFromInt(@as(usize, @intCast(callback)));
    f();
}
