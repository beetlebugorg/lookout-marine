//! The interface `lookout` for Zig. Written by lookout.tcl from lookout.wit: do not edit.

const std = @import("std");

pub const Handle = enum(i32) { none = 0, _ };
pub const Item = enum(i32) { none = 0, _ };
pub const Callback = *const fn () void;

pub const Health = enum(i32) { none, old, good };
pub const ShipField = enum(i32) { mmsi, lat, lon, speed, course, heading, age, kind, aid, virtual, off_place, distress, @"test" };
pub const Color = enum(i32) { boat, ship, danger, track, port, starboard, warning, own };
pub const Symbol = enum(i32) { boat, ship, aid, virtual_aid, distress, mark, dot, ring };
pub const Shade = enum(i32) { card, ink, soft, line, accent, warn, bad };
pub const Unit = enum(i32) { none, meters, meters_per_second, degrees, kelvin, seconds, percent };
pub const Level = enum(i32) { alarm, warning, notice };
pub const ShipState = enum(i32) { fine, old, warning, danger };
pub const NetEvent = enum(i32) { opened, data, closed };
pub const State = enum(i32) { starting, running, waiting, stopped, notice };

const imp = struct {
    extern "lookout" fn value(path_ptr: [*]const u8, path_len: usize) f64;
    extern "lookout" fn position(out_ptr: [*]f64, out_cap: usize) i32;
    extern "lookout" fn age(path_ptr: [*]const u8, path_len: usize) f64;
    extern "lookout" fn health_of(path_ptr: [*]const u8, path_len: usize) i32;
    extern "lookout" fn watch(paths_ptr: [*]const u8, paths_len: usize, c: i32) i32;
    extern "lookout" fn publish(source_ptr: [*]const u8, source_len: usize, paths_ptr: [*]const u8, paths_len: usize, values_ptr: [*]const f64, values_count: usize, age_in: f64) i32;
    extern "lookout" fn publish_position(source_ptr: [*]const u8, source_len: usize, lat: f64, lon: f64, age_in: f64) i32;
    extern "lookout" fn ships(out_ptr: [*]f64, out_cap: usize) i32;
    extern "lookout" fn ship_name(mmsi: f64, out_ptr: [*]u8, out_cap: usize) i32;
    extern "lookout" fn ships_watch(c: i32) i32;
    extern "lookout" fn ship_publish(source_ptr: [*]const u8, source_len: usize, name_ptr: [*]const u8, name_len: usize, fields_ptr: [*]const f64, fields_count: usize) i32;
    extern "lookout" fn layer_line(points_ptr: [*]const f64, points_count: usize, c: i32, width: f64, dash: i32) i32;
    extern "lookout" fn layer_area(points_ptr: [*]const f64, points_count: usize, c: i32, opacity: f64) i32;
    extern "lookout" fn layer_symbol(s: i32, lat: f64, lon: f64, turn: f64, c: i32) i32;
    extern "lookout" fn layer_text(lat: f64, lon: f64, text_ptr: [*]const u8, text_len: usize, c: i32) i32;
    extern "lookout" fn item_coords_set(i: i32, points_ptr: [*]const f64, points_count: usize) void;
    extern "lookout" fn item_old(i: i32, on: i32) void;
    extern "lookout" fn item_turn(i: i32, turn: f64) void;
    extern "lookout" fn item_color(i: i32, c: i32) void;
    extern "lookout" fn item_follow(i: i32, on: i32) void;
    extern "lookout" fn item_ship(i: i32, mmsi: f64) void;
    extern "lookout" fn item_bind(i: i32, c: i32) void;
    extern "lookout" fn item_card(i: i32, title_ptr: [*]const u8, title_len: usize, lines_ptr: [*]const u8, lines_len: usize) void;
    extern "lookout" fn item_delete(i: i32) void;
    extern "lookout" fn view(out_ptr: [*]f64, out_cap: usize) i32;
    extern "lookout" fn view_watch(c: i32) i32;
    extern "lookout" fn color_of(s: i32) i32;
    extern "lookout" fn look_watch(c: i32) i32;
    extern "lookout" fn in_words(value_in: f64, u: i32, out_ptr: [*]u8, out_cap: usize) i32;
    extern "lookout" fn bar(name_ptr: [*]const u8, name_len: usize, value_in: f64, u: i32, h: i32) void;
    extern "lookout" fn alarm(key_ptr: [*]const u8, key_len: usize, l: i32, title_ptr: [*]const u8, title_len: usize, text_ptr: [*]const u8, text_len: usize, mmsi: f64) i32;
    extern "lookout" fn alarm_over(key_ptr: [*]const u8, key_len: usize, text_ptr: [*]const u8, text_len: usize) void;
    extern "lookout" fn ships_judge(fields_ptr: [*]const f64, fields_count: usize) void;
    extern "lookout" fn tcp(host_ptr: [*]const u8, host_len: usize, port: i32, c: i32) i32;
    extern "lookout" fn udp(port: i32, c: i32) i32;
    extern "lookout" fn web_socket(url_ptr: [*]const u8, url_len: usize, c: i32) i32;
    extern "lookout" fn http_get(url_ptr: [*]const u8, url_len: usize, c: i32) i32;
    extern "lookout" fn send(h: i32, data_ptr: [*]const u8, data_len: usize) i32;
    extern "lookout" fn event_net() i32;
    extern "lookout" fn event_data(out_ptr: [*]u8, out_cap: usize) i32;
    extern "lookout" fn event_status() i32;
    extern "lookout" fn setting(key_ptr: [*]const u8, key_len: usize, out_ptr: [*]u8, out_cap: usize) i32;
    extern "lookout" fn setting_items(key_ptr: [*]const u8, key_len: usize, out_ptr: [*]u8, out_cap: usize) i32;
    extern "lookout" fn settings_watch(c: i32) i32;
    extern "lookout" fn store_get(key_ptr: [*]const u8, key_len: usize, out_ptr: [*]u8, out_cap: usize) i32;
    extern "lookout" fn store_set(key_ptr: [*]const u8, key_len: usize, data_ptr: [*]const u8, data_len: usize) i32;
    extern "lookout" fn tell(message_ptr: [*]const u8, message_len: usize) void;
    extern "lookout" fn told(c: i32) i32;
    extern "lookout" fn timer(seconds: f64, again: i32, c: i32) i32;
    extern "lookout" fn end(h: i32) void;
    extern "lookout" fn now() f64;
    extern "lookout" fn clock() f64;
    extern "lookout" fn status(source_ptr: [*]const u8, source_len: usize, s: i32, text_ptr: [*]const u8, text_len: usize) void;
    extern "lookout" fn script(out_ptr: [*]u8, out_cap: usize) i32;
    extern "lookout" fn last_error(out_ptr: [*]u8, out_cap: usize) i32;
    extern "lookout" fn log(text_ptr: [*]const u8, text_len: usize) void;
};

/// A path has the name of Signal K, such as "environment.wind.speedTrue". All
/// values stay the same until the plugin returns. NaN is no value.
/// 
/// With more than one source for a value, the app takes the first good one in
/// the order that the person gave them, and goes to the next when it gets old.
pub fn value(path: []const u8) f64 {
    return imp.value(path.ptr, path.len);
}

/// LAT LON of one source, never a mix of two.
/// An old one comes too, so look at `age` or `health-of` first.
pub fn position(out: []f64) []f64 {
    return out[0..@min(out.len, @as(usize, @intCast(imp.position(out.ptr, out.len))))];
}

/// The seconds since the value came. "navigation.position" is the position.
pub fn age(path: []const u8) f64 {
    return imp.age(path.ptr, path.len);
}

pub fn healthOf(path: []const u8) Health {
    return @fromBackingInt(imp.health_of(path.ptr, path.len));
}

/// Calls back after a change of one of these, and when one of them gets old or
/// goes away. At most 10 times each second.
pub fn watch(paths: []const []const u8, c: Callback) Handle {
    const buf = packWords(paths);
    defer std.heap.wasm_allocator.free(buf);
    return @fromBackingInt(imp.watch(buf.ptr, buf.len, @intCast(@intFromPtr(c))));
}

/// Gives values to the boat, all of them or none. `age` is how old they are, in
/// seconds. NaN says that the source has no value any more. This is also how a
/// plugin talks to other plugins: a path with the ID of the plugin in front, such
/// as "org.example.polar.target", is its own.
pub fn publish(source: []const u8, paths: []const []const u8, values: []const f64, age_in: f64) bool {
    const buf = packWords(paths);
    defer std.heap.wasm_allocator.free(buf);
    return imp.publish(source.ptr, source.len, buf.ptr, buf.len, values.ptr, values.len, age_in) != 0;
}

pub fn publishPosition(source: []const u8, lat: f64, lon: f64, age_in: f64) bool {
    return imp.publish_position(source.ptr, source.len, lat, lon, age_in) != 0;
}

/// All ships in one list: the 13 fields of the first ship, then of the next one.
pub fn ships(out: []f64) []f64 {
    return out[0..@min(out.len, @as(usize, @intCast(imp.ships(out.ptr, out.len))))];
}

pub fn shipName(mmsi: f64, out: []u8) []u8 {
    return out[0..@min(out.len, @as(usize, @intCast(imp.ship_name(mmsi, out.ptr, out.len))))];
}

/// After a change, and when a ship goes away. A ship gets old with no event.
pub fn shipsWatch(c: Callback) Handle {
    return @fromBackingInt(imp.ships_watch(@intCast(@intFromPtr(c))));
}

/// Gives one ship with its 13 fields. NaN leaves a field as it is, and so does an
/// empty name. Infinity as the speed, the course, or the heading says that the ship has
/// none now: with an old one, an alarm of a collision can stay away. The core finds a
/// beacon of distress by its MMSI.
pub fn shipPublish(source: []const u8, name: []const u8, fields: []const f64) bool {
    return imp.ship_publish(source.ptr, source.len, name.ptr, name.len, fields.ptr, fields.len) != 0;
}

pub fn layerLine(points: []const f64, c: Color, width: f64, dash: bool) Item {
    return @fromBackingInt(imp.layer_line(points.ptr, points.len, @backingInt(c), width, @intFromBool(dash)));
}

pub fn layerArea(points: []const f64, c: Color, opacity: f64) Item {
    return @fromBackingInt(imp.layer_area(points.ptr, points.len, @backingInt(c), opacity));
}

pub fn layerSymbol(s: Symbol, lat: f64, lon: f64, turn: f64, c: Color) Item {
    return @fromBackingInt(imp.layer_symbol(@backingInt(s), lat, lon, turn, @backingInt(c)));
}

pub fn layerText(lat: f64, lon: f64, text: []const u8, c: Color) Item {
    return @fromBackingInt(imp.layer_text(lat, lon, text.ptr, text.len, @backingInt(c)));
}

pub fn itemCoordsSet(i: Item, points: []const f64) void {
    imp.item_coords_set(@backingInt(i), points.ptr, points.len);
}

/// Something that is too old to act on: the app draws an outline and no fill.
pub fn itemOld(i: Item, on: bool) void {
    imp.item_old(@backingInt(i), @intFromBool(on));
}

/// Turns a symbol: degrees clockwise from north.
pub fn itemTurn(i: Item, turn: f64) void {
    imp.item_turn(@backingInt(i), turn);
}

pub fn itemColor(i: Item, c: Color) void {
    imp.item_color(@backingInt(i), @backingInt(c));
}

/// The item moves with the boat between two positions of the GPS. A symbol and a text stand
/// on the boat then. A line keeps its shape, and its first point is on the boat.
pub fn itemFollow(i: Item, on: bool) void {
    imp.item_follow(@backingInt(i), @intFromBool(on));
}

/// The symbol is this ship. Its alarm and its row on the page "Ships around you" then open
/// its card.
pub fn itemShip(i: Item, mmsi: f64) void {
    imp.item_ship(@backingInt(i), mmsi);
}

/// A tap on a symbol or a text. The app shows its card too: the title, or the name of
/// the plugin, and the lines. "Speed: 5 kn" is a line with a name.
pub fn itemBind(i: Item, c: Callback) void {
    imp.item_bind(@backingInt(i), @intCast(@intFromPtr(c)));
}

pub fn itemCard(i: Item, title: []const u8, lines: []const []const u8) void {
    const buf = packWords(lines);
    defer std.heap.wasm_allocator.free(buf);
    imp.item_card(@backingInt(i), title.ptr, title.len, buf.ptr, buf.len);
}

pub fn itemDelete(i: Item) void {
    imp.item_delete(@backingInt(i));
}

/// WEST SOUTH EAST NORTH and the scale of the part of the chart that shows.
pub fn view(out: []f64) []f64 {
    return out[0..@min(out.len, @as(usize, @intCast(imp.view(out.ptr, out.len))))];
}

pub fn viewWatch(c: Callback) Handle {
    return @fromBackingInt(imp.view_watch(@intCast(@intFromPtr(c))));
}

pub fn colorOf(s: Shade) u32 {
    return @bitCast(imp.color_of(@backingInt(s)));
}

/// Calls back when these colors change, as at night.
pub fn lookWatch(c: Callback) Handle {
    return @fromBackingInt(imp.look_watch(@intCast(@intFromPtr(c))));
}

pub fn inWords(value_in: f64, u: Unit, out: []u8) []u8 {
    return out[0..@min(out.len, @as(usize, @intCast(imp.in_words(value_in, @backingInt(u), out.ptr, out.len))))];
}

/// One number of the plugin, which the app draws like speed and depth. A press
/// opens the panel.
/// The app greys it when it is `old`. The name has 24 letters at most, and it cannot be
/// one of a number of the boat, such as "Speed".
pub fn bar(name: []const u8, value_in: f64, u: Unit, h: Health) void {
    imp.bar(name.ptr, name.len, value_in, @backingInt(u), @backingInt(h));
}

pub fn alarm(key: []const u8, l: Level, title: []const u8, text: []const u8, mmsi: f64) bool {
    return imp.alarm(key.ptr, key.len, @backingInt(l), title.ptr, title.len, text.ptr, text.len, mmsi) != 0;
}

/// Its reason is over. Only the person puts away an alarm that sounded, and `text`, if
/// there is one, says what happened: "The ship passed at 0.4 nm".
pub fn alarmOver(key: []const u8, text: []const u8) void {
    imp.alarm_over(key.ptr, key.len, text.ptr, text.len);
}

pub fn shipsJudge(fields: []const f64) void {
    imp.ships_judge(fields.ptr, fields.len);
}

pub fn tcp(host: []const u8, port: i32, c: Callback) Handle {
    return @fromBackingInt(imp.tcp(host.ptr, host.len, port, @intCast(@intFromPtr(c))));
}

pub fn udp(port: i32, c: Callback) Handle {
    return @fromBackingInt(imp.udp(port, @intCast(@intFromPtr(c))));
}

pub fn webSocket(url: []const u8, c: Callback) Handle {
    return @fromBackingInt(imp.web_socket(url.ptr, url.len, @intCast(@intFromPtr(c))));
}

pub fn httpGet(url: []const u8, c: Callback) Handle {
    return @fromBackingInt(imp.http_get(url.ptr, url.len, @intCast(@intFromPtr(c))));
}

/// For TCP and WebSocket. A WebSocket sends and gets text only.
pub fn send(h: Handle, data: []const u8) bool {
    return imp.send(@backingInt(h), data.ptr, data.len) != 0;
}

pub fn eventNet() NetEvent {
    return @fromBackingInt(imp.event_net());
}

/// The data, or why it closed. For `http-get`, all of the body with `closed`.
pub fn eventData(out: []u8) []u8 {
    return out[0..@min(out.len, @as(usize, @intCast(imp.event_data(out.ptr, out.len))))];
}

/// The status of HTTP, such as 200, or the code that a WebSocket closed with. 0 when
/// no answer came.
pub fn eventStatus() i32 {
    return imp.event_status();
}

/// The manifest names the settings, and the app shows them. It also names the
/// services that the app looks for in the network of the boat. A list has items, and
/// `setting` gives a field of one: "servers/local/host". A switch gives "1" or "0".
pub fn setting(key: []const u8, out: []u8) []u8 {
    return out[0..@min(out.len, @as(usize, @intCast(imp.setting(key.ptr, key.len, out.ptr, out.len))))];
}

/// The ID of each item, in the order of the person.
pub fn settingItems(key: []const u8, out: []u8) Words {
    return .{ .rest = out[0..@min(out.len, @as(usize, @intCast(imp.setting_items(key.ptr, key.len, out.ptr, out.len))))] };
}

pub fn settingsWatch(c: Callback) Handle {
    return @fromBackingInt(imp.settings_watch(@intCast(@intFromPtr(c))));
}

/// It stays when the app closes: 1,000,000 bytes in all, and 65,536 for one key. An
/// empty value removes the key.
pub fn storeGet(key: []const u8, out: []u8) []u8 {
    return out[0..@min(out.len, @as(usize, @intCast(imp.store_get(key.ptr, key.len, out.ptr, out.len))))];
}

pub fn storeSet(key: []const u8, data: []const u8) bool {
    return imp.store_set(key.ptr, key.len, data.ptr, data.len) != 0;
}

/// Between the two parts of one plugin.
pub fn tell(message: []const u8) void {
    imp.tell(message.ptr, message.len);
}

pub fn told(c: Callback) Handle {
    return @fromBackingInt(imp.told(@intCast(@intFromPtr(c))));
}

pub fn timer(seconds: f64, again: bool, c: Callback) Handle {
    return @fromBackingInt(imp.timer(seconds, @intFromBool(again), @intCast(@intFromPtr(c))));
}

/// Ends a watch, a timer, or a connection.
pub fn end(h: Handle) void {
    imp.end(@backingInt(h));
}

/// Seconds since 1970, and a clock that never jumps.
pub fn now() f64 {
    return imp.now();
}

pub fn clock() f64 {
    return imp.clock();
}

pub fn status(source: []const u8, s: State, text: []const u8) void {
    imp.status(source.ptr, source.len, @backingInt(s), text.ptr, text.len);
}

/// The text of main.tcl of a plugin that is written in Tcl.
pub fn script(out: []u8) []u8 {
    return out[0..@min(out.len, @as(usize, @intCast(imp.script(out.ptr, out.len))))];
}

pub fn lastError(out: []u8) []u8 {
    return out[0..@min(out.len, @as(usize, @intCast(imp.last_error(out.ptr, out.len))))];
}

pub fn log(text: []const u8) void {
    imp.log(text.ptr, text.len);
}

/// The words of a list that a function gave: `while (words.next()) |word|`
pub const Words = struct {
    rest: []const u8,

    pub fn next(w: *Words) ?[]const u8 {
        if (w.rest.len < 4) return null;
        const n = std.mem.readInt(u32, w.rest[0..4], .little);
        if (n > w.rest.len - 4) return null;
        defer w.rest = w.rest[4 + n ..];
        return w.rest[4..][0..n];
    }
};

/// The words of a list: for each one, its length and its bytes.
fn packWords(words: []const []const u8) []u8 {
    var n: usize = 0;
    for (words) |w| n += 4 + w.len;
    const buf = std.heap.wasm_allocator.alloc(u8, n) catch @panic("no memory");
    n = 0;
    for (words) |w| {
        std.mem.writeInt(u32, buf[n..][0..4], @intCast(w.len), .little);
        @memcpy(buf[n + 4 ..][0..w.len], w);
        n += 4 + w.len;
    }
    return buf;
}
