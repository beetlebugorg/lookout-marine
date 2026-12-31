//! The module of a plugin of Lookout Marine in Zig: `tk` is its panel, and `boat`
//! is the boat, the ships, the chart, and the network (../lookout.wit).
//!
//!   const lookout = @import("lookout");
//!   export fn app_init() void { ... }     // the panel opens

pub const tk = @import("tk.zig");
pub const boat = @import("boat.zig");
/// The connections that a person keeps, such as the gateways of a boat
pub const Links = @import("links.zig").Links;

/// The values of one piece of data. They go to the boat together.
///
///   var values: lookout.Values = .{ .source = link.id() };
///   values.add("environment.depth.belowTransducer", 4.2, 0);
///   values.send();
pub const Values = struct {
    source: []const u8,
    paths: [32][]const u8 = undefined,
    values: [32]f64 = undefined,
    n: usize = 0,
    age: f64 = 0,

    /// `age` is how old it is, in seconds. NaN takes the value back. The path must stay
    /// until `send`.
    pub fn add(v: *Values, path: []const u8, value: f64, age: f64) void {
        if (v.n == v.paths.len or (v.n > 0 and v.age != age)) v.send();
        v.paths[v.n] = path;
        v.values[v.n] = value;
        v.age = age;
        v.n += 1;
    }
    /// The place of the boat. It goes at once.
    pub fn at(v: *Values, lat: f64, lon: f64, age: f64) void {
        _ = boat.publishPosition(v.source, lat, lon, age);
    }
    pub fn send(v: *Values) void {
        if (v.n > 0) _ = boat.publish(v.source, v.paths[0..v.n], v.values[0..v.n], v.age);
        v.n = 0;
    }
};

/// The place of the boat as LAT and LON, or null when it is unknown or too old to act on.
pub fn place() ?[2]f64 {
    if (boat.healthOf("navigation.position") != .good) return null;
    var at: [2]f64 = undefined;
    return if (boat.position(&at).len == 2) at else null;
}

/// A setting of the kind `number`. NaN when the manifest has no such setting.
pub fn number(key: []const u8) f64 {
    var room: [40]u8 = undefined;
    return @import("std").fmt.parseFloat(f64, boat.setting(key, &room)) catch @import("std").math.nan(f64);
}

/// One line of the layer, which is there or not:
///
///   var course: lookout.Line = .{ .color = .boat, .width = 1.5 };
///   course.show(&.{ 38.97, -76.47, 38.98, -76.46 });
///   course.hide();
pub const Line = struct {
    item: boat.Item = .none,
    color: boat.Color,
    width: f64 = 1.5,
    dash: bool = false,
    /// It moves with the boat between two positions.
    follow: bool = false,

    pub fn show(l: *Line, points: []const f64) void {
        if (l.item != .none) return boat.itemCoordsSet(l.item, points);
        l.item = boat.layerLine(points, l.color, l.width, l.dash);
        if (l.follow) boat.itemFollow(l.item, true);
    }
    pub fn paint(l: *Line, color: boat.Color) void {
        if (l.item != .none and l.color != color) boat.itemColor(l.item, color);
        l.color = color;
    }
    pub fn hide(l: *Line) void {
        if (l.item != .none) boat.itemDelete(l.item);
        l.item = .none;
    }
};

/// One sign of the layer, which is there or not. `show` sends only what changed.
pub const Sign = struct {
    item: boat.Item = .none,
    sign: boat.Sign,
    color: boat.Color,
    follow: bool = false,
    old: bool = false,
    at: [2]f64 = .{ 0, 0 },
    turn: f64 = 0,

    pub fn show(s: *Sign, lat: f64, lon: f64, turn: f64) void {
        if (s.item == .none) {
            s.item = boat.layerSign(s.sign, lat, lon, turn, s.color);
            if (s.follow) boat.itemFollow(s.item, true);
            if (s.old) boat.itemOld(s.item, true);
        } else {
            if (s.at[0] != lat or s.at[1] != lon) boat.itemCoordsSet(s.item, &.{ lat, lon });
            if (s.turn != turn) boat.itemTurn(s.item, turn);
        }
        s.at = .{ lat, lon };
        s.turn = turn;
    }
    pub fn paint(s: *Sign, color: boat.Color) void {
        if (s.item != .none and s.color != color) boat.itemColor(s.item, color);
        s.color = color;
    }
    /// Too old to act on: an outline and no fill
    pub fn grow(s: *Sign, old: bool) void {
        if (s.item != .none and s.old != old) boat.itemOld(s.item, old);
        s.old = old;
    }
    pub fn hide(s: *Sign) void {
        if (s.item != .none) boat.itemDelete(s.item);
        s.item = .none;
    }
};

/// The words of a list that a function gave: `var w: lookout.Words = .{ .rest = boat.settingItems(...) };`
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
