//! The commands of Lookout in an Android app. The runtime of ztk calls
//! `register` before it runs `main.tcl`: see `android` in build.zig.
const ztcl = @import("ztcl");
const main = @import("main.zig");

pub fn register(it: *ztcl.Interp) !void {
    try main.startAndroid(it);
}
