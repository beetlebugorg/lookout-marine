//! `lookout::setup`: what the app itself remembers from start to start, each a yes
//! or a no. `done` says whether a person went through the first start. The steps are
//! in `app/setup/`. The flow of the core (`lookout_setup_*`) asks again at each
//! start with no chart, and this app asks one time. `full` says whether the window
//! fills the screen, so a plotter on a boat comes back as it was.

const ztcl = @import("ztcl");
const c_api = @import("../c.zig");
const command = @import("../command.zig");
const Chart = @import("../chart.zig").Chart;

pub const run = command.area("setup", .{ .done = done, .full = full });

const Flag = struct { name: [:0]const u8, on: bool = false };

/// Only the main thread.
var went_through: Flag = .{ .name = "done" };
var fills: Flag = .{ .name = "full" };

/// Reads the settings of the last time, before the chart thread starts.
pub fn recall(ch: *Chart) void {
    const s = ch.store orelse return;
    for ([_]*Flag{ &went_through, &fills }) |f| f.on = ch.api.store_flag(s, c_api.store_setup, f.name, 0) != 0;
}

fn done(c: command.Call) ztcl.Error!ztcl.Value {
    return flag(c, &went_through);
}

fn full(c: command.Call) ztcl.Error!ztcl.Value {
    return flag(c, &fills);
}

/// The value, and with one more word a new one, which the next start has too.
fn flag(c: command.Call, f: *Flag) ztcl.Error!ztcl.Value {
    try c.count(0, 1, "?bool?");
    if (c.args.len == 1) {
        const new = try c.boolean(0);
        if (new != f.on) try command.app.chart.keep(save, Flag{ .name = f.name, .on = new });
        f.on = new;
    }
    return .{ .int = @intFromBool(f.on) };
}

fn save(x: *Chart, f: Flag) void {
    const store = x.store orelse return;
    x.api.store_set_flag(store, c_api.store_setup, f.name, @intFromBool(f.on));
    x.api.store_flush(store);
}
