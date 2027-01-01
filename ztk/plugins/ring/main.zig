//! A ring around the boat, at a distance that the person chooses.

const std = @import("std");
const lookout = @import("lookout");
const boat = lookout.boat;
const tk = lookout.tk;

// ---- The part that always runs: the ring on the chart

var ring: lookout.Line = .{ .color = .boat, .dash = true };

export fn work_init() void {
    draw();
    _ = boat.watch(&.{"navigation.position"}, draw);
    _ = boat.settingsWatch(draw);
}

fn draw() void {
    // An old position is no place for a ring.
    const at = lookout.place() orelse return ring.hide();
    // One minute of latitude is one nautical mile.
    const far = lookout.number("miles") / 60;
    var points: [2 * 73]f64 = undefined;
    for (0..73) |i| {
        const angle = std.math.degreesToRadians(@as(f64, @floatFromInt(i)) * 5);
        const north = far * @cos(angle);
        const east = far * @sin(angle);
        points[2 * i] = at[0] + north;
        points[2 * i + 1] = at[1] + east / @cos(std.math.degreesToRadians(at[0]));
    }
    ring.show(&points);
}

// ---- The panel, while it is open

var words: tk.Widget = .none;

export fn app_init() void {
    words = tk.label(tk.root());
    tk.pack(words, .top, .none, false, 0, 40);
    say();
    _ = boat.watch(&.{"navigation.speedOverGround"}, say);
    _ = boat.settingsWatch(say);
}

fn say() void {
    var room: [80]u8 = undefined;
    const speed = boat.value("navigation.speedOverGround");
    if (boat.healthOf("navigation.speedOverGround") != .good or speed < 0.1) {
        return tk.setStr(words, .text, "The boat does not move.");
    }
    const minutes = lookout.number("miles") * 1852 / speed / 60;
    tk.setStr(words, .text, std.fmt.bufPrint(&room, "The ring is {d:.0} minutes away.", .{minutes}) catch return);
}
