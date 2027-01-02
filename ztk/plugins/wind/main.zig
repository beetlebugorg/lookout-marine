//! Wind: a plugin with a panel of its own. The panel shows where the wind comes from,
//! and how strong it is. The part that always runs gives the app one number for the bar.
//!
//! Copyright (c) 2026 Jeremy Collins

const std = @import("std");
const lookout = @import("lookout");
const tk = lookout.tk;
const boat = lookout.boat;

const speed_path = "environment.wind.speedTrue";
const from_path = "environment.wind.directionTrue";

/// The dial: its size, and the way from the middle to the ring.
const size = 240;
const middle = size / 2;
const ring = 96;

var dial: tk.Widget = .none;
var circle: tk.Item = .none;
var hand: tk.Item = .none;
var head: tk.Item = .none;
var strong: tk.Widget = .none;
var from: tk.Widget = .none;
var ticks: [12]tk.Item = @splat(.none);
var names: [4]tk.Item = @splat(.none);

// ---- The part that always runs

export fn work_init() void {
    number();
    _ = boat.watch(&.{speed_path}, number);
}

fn number() void {
    boat.bar("Wind", boat.value(speed_path), .meters_per_second, boat.healthOf(speed_path));
}

// ---- The panel, while it is open

export fn app_init() void {
    dial = tk.canvas(tk.root());
    tk.setInt(dial, .width, size);
    tk.setInt(dial, .height, size);
    tk.setInt(dial, .highlightthickness, 0);
    tk.pack(dial, .top, .none, false, 0, 20);

    circle = tk.canvasOval(dial, middle - ring, middle - ring, middle + ring, middle + ring);
    tk.itemSetF64(dial, circle, .width, 2);
    for (&ticks, 0..) |*t, i| {
        const a = @as(f64, @floatFromInt(i)) * 30;
        t.* = tk.canvasLine(dial, &(at(a, ring - if (i % 3 == 0) @as(f64, 12) else 7) ++ at(a, ring)));
        tk.itemSetF64(dial, t.*, .width, 2);
    }
    for (&names, [_][]const u8{ "N", "E", "S", "W" }, 0..) |*n, text, i| {
        const p = at(@as(f64, @floatFromInt(i)) * 90, ring + 13);
        n.* = tk.canvasText(dial, p[0], p[1], text);
    }
    hand = tk.canvasLine(dial, &(at(0, ring) ++ at(0, 54)));
    tk.itemSetF64(dial, hand, .width, 6);
    head = tk.canvasLine(dial, &(at(-7, 66) ++ at(0, 48) ++ at(7, 66)));
    tk.itemSetF64(dial, head, .width, 6);
    strong = tk.label(tk.root());
    tk.setFont(strong, tk.fontNew("Inter", 28, true));
    tk.pack(strong, .top, .none, false, 0, 0);
    from = tk.label(tk.root());
    tk.pack(from, .top, .none, false, 0, 4);

    look();
    _ = boat.lookWatch(look);
    wind();
    _ = boat.watch(&.{ speed_path, from_path }, wind);
}

/// The point on the dial at `degrees` from north, `far` from the middle.
fn at(degrees: f64, far: f64) [2]f64 {
    const a = std.math.degreesToRadians(degrees);
    return .{ middle + far * @sin(a), middle - far * @cos(a) };
}

fn look() void {
    tk.setColor(dial, .background, boat.colorOf(.card));
    tk.itemSetColor(dial, circle, .outline, boat.colorOf(.line));
    for (ticks) |t| tk.itemSetColor(dial, t, .fill, boat.colorOf(.soft));
    for (names) |n| tk.itemSetColor(dial, n, .fill, boat.colorOf(.soft));
    wind();
}

var room: [64]u8 = undefined;
var line: [80]u8 = undefined;

fn wind() void {
    const speed = boat.value(speed_path);
    const health = boat.healthOf(speed_path);

    // An old wind has no hand and no color: nobody may sail by it.
    const live = health == .good and boat.healthOf(from_path) == .good;
    tk.itemSetInt(dial, hand, .state, @backingInt(if (live) tk.State.normal else tk.State.hidden));
    tk.itemSetInt(dial, head, .state, @backingInt(if (live) tk.State.normal else tk.State.hidden));
    // An old number is pale, as in the numbers of the boat.
    tk.setColor(strong, .foreground, boat.colorOf(if (live) .ink else .soft));
    tk.setStr(strong, .text, if (health == .none) "\u{2013} \u{2013}" else boat.inWords(speed, .meters_per_second, &room));
    if (!live) return tk.setStr(from, .text, if (health == .none) "No wind yet" else "Old wind data");
    const a = boat.value(from_path);
    tk.itemCoordsSet(dial, hand, &(at(a, ring) ++ at(a, 54)));
    tk.itemCoordsSet(dial, head, &(at(a - 11, 70) ++ at(a, 48) ++ at(a + 11, 70)));
    for ([_]tk.Item{ hand, head }) |i| tk.itemSetColor(dial, i, .fill, boat.colorOf(.accent));
    tk.setStr(from, .text, std.fmt.bufPrint(&line, "from {s}", .{boat.inWords(a, .degrees, &room)}) catch "");
}
