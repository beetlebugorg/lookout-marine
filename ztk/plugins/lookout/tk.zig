//! The interface `tk` for Zig. Written by lookout.tcl from tk.wit: do not edit.

const std = @import("std");

pub const Widget = enum(i32) { none = 0, _ };
pub const Item = enum(i32) { none = 0, _ };
pub const Variable = enum(i32) { none = 0, _ };
pub const Font = enum(i32) { none = 0, _ };
pub const Timer = enum(i32) { none = 0, _ };
pub const Callback = *const fn () void;

pub const Opt = enum(i32) { text, width, height, background, foreground, fill, outline, anchor, state, justify, relief, orient, borderwidth, highlightthickness, padx, pady, from, to, resolution, value, show, wraplength, dash, textvariable, variable, length, takefocus };
pub const Anchor = enum(i32) { center, n, ne, e, se, s, sw, w, nw };
pub const State = enum(i32) { normal, disabled, hidden, readonly, active };
pub const Justify = enum(i32) { left, center, right };
pub const Relief = enum(i32) { flat, raised, sunken, groove, ridge, solid };
pub const Orient = enum(i32) { horizontal, vertical };
pub const Side = enum(i32) { top, bottom, left, right };
pub const Fill = enum(i32) { none, x, y, both };
pub const EventKind = enum(i32) { button_press, button_release, button_motion, motion, double_click, enter, leave, wheel, focus_in, focus_out, key_press };

const imp = struct {
    extern "tk" fn root() i32;
    extern "tk" fn frame(parent: i32) i32;
    extern "tk" fn label(parent: i32) i32;
    extern "tk" fn button(parent: i32) i32;
    extern "tk" fn entry(parent: i32) i32;
    extern "tk" fn checkbutton(parent: i32) i32;
    extern "tk" fn radiobutton(parent: i32) i32;
    extern "tk" fn scale(parent: i32) i32;
    extern "tk" fn listbox(parent: i32) i32;
    extern "tk" fn text(parent: i32) i32;
    extern "tk" fn canvas(parent: i32) i32;
    extern "tk" fn toplevel(parent: i32) i32;
    extern "tk" fn scrollbar(parent: i32) i32;
    extern "tk" fn destroy(w: i32) void;
    extern "tk" fn set_id(w: i32, id_ptr: [*]const u8, id_len: usize) void;
    extern "tk" fn set_str(w: i32, o: i32, value_ptr: [*]const u8, value_len: usize) void;
    extern "tk" fn set_int(w: i32, o: i32, value: i32) void;
    extern "tk" fn set_f64(w: i32, o: i32, value: f64) void;
    extern "tk" fn set_bool(w: i32, o: i32, value: i32) void;
    extern "tk" fn set_color(w: i32, o: i32, value: i32) void;
    extern "tk" fn set_var(w: i32, o: i32, v: i32) void;
    extern "tk" fn set_font(w: i32, f: i32) void;
    extern "tk" fn get_str(w: i32, o: i32, out_ptr: [*]u8, out_cap: usize) i32;
    extern "tk" fn get_int(w: i32, o: i32) i32;
    extern "tk" fn get_f64(w: i32, o: i32) f64;
    extern "tk" fn get_bool(w: i32, o: i32) i32;
    extern "tk" fn on_command(w: i32, callback: i32) void;
    extern "tk" fn bind(w: i32, e: i32, callback: i32) void;
    extern "tk" fn bind_key(w: i32, key_ptr: [*]const u8, key_len: usize, callback: i32, stop: i32) void;
    extern "tk" fn bind_sequence(w: i32, sequence_ptr: [*]const u8, sequence_len: usize, callback: i32, stop: i32) void;
    extern "tk" fn after(ms: i32, callback: i32) i32;
    extern "tk" fn after_cancel(t: i32) void;
    extern "tk" fn event_x() i32;
    extern "tk" fn event_y() i32;
    extern "tk" fn event_root_x() i32;
    extern "tk" fn event_root_y() i32;
    extern "tk" fn event_button() i32;
    extern "tk" fn event_delta() i32;
    extern "tk" fn event_key(out_ptr: [*]u8, out_cap: usize) i32;
    extern "tk" fn pack(w: i32, s: i32, f: i32, expand: i32, padx: i32, pady: i32) void;
    extern "tk" fn grid(w: i32, row: i32, column: i32, rowspan: i32, columnspan: i32, sticky: i32, padx: i32, pady: i32) void;
    extern "tk" fn grid_columnconfigure(parent: i32, index: i32, weight: i32) void;
    extern "tk" fn grid_rowconfigure(parent: i32, index: i32, weight: i32) void;
    extern "tk" fn place(w: i32, x: i32, y: i32, width: i32, height: i32) void;
    extern "tk" fn focus(w: i32) void;
    extern "tk" fn update() void;
    extern "tk" fn window_title(w: i32, title_ptr: [*]const u8, title_len: usize) void;
    extern "tk" fn window_geometry(w: i32, width: i32, height: i32) void;
    extern "tk" fn entry_get(w: i32, out_ptr: [*]u8, out_cap: usize) i32;
    extern "tk" fn entry_set(w: i32, value_ptr: [*]const u8, value_len: usize) void;
    extern "tk" fn entry_insert(w: i32, index: i32, value_ptr: [*]const u8, value_len: usize) void;
    extern "tk" fn entry_delete(w: i32, first: i32, last: i32) void;
    extern "tk" fn entry_select(w: i32, first: i32, last: i32) void;
    extern "tk" fn entry_cursor(w: i32, index: i32) void;
    extern "tk" fn listbox_insert(w: i32, index: i32, value_ptr: [*]const u8, value_len: usize) void;
    extern "tk" fn listbox_delete(w: i32, first: i32, last: i32) void;
    extern "tk" fn listbox_selection(w: i32) i32;
    extern "tk" fn listbox_size(w: i32) i32;
    extern "tk" fn text_insert(w: i32, value_ptr: [*]const u8, value_len: usize) void;
    extern "tk" fn text_get(w: i32, out_ptr: [*]u8, out_cap: usize) i32;
    extern "tk" fn text_delete(w: i32) void;
    extern "tk" fn scale_get(w: i32) f64;
    extern "tk" fn scale_set(w: i32, value: f64) void;
    extern "tk" fn scrollbar_attach(bar: i32, target: i32, vertical: i32) void;
    extern "tk" fn variable_new() i32;
    extern "tk" fn variable_set(v: i32, value_ptr: [*]const u8, value_len: usize) void;
    extern "tk" fn variable_get(v: i32, out_ptr: [*]u8, out_cap: usize) i32;
    extern "tk" fn variable_free(v: i32) void;
    extern "tk" fn font_new(family_ptr: [*]const u8, family_len: usize, size: i32, bold: i32) i32;
    extern "tk" fn font_free(f: i32) void;
    extern "tk" fn canvas_rect(c: i32, x1: f64, y1: f64, x2: f64, y2: f64) i32;
    extern "tk" fn canvas_oval(c: i32, x1: f64, y1: f64, x2: f64, y2: f64) i32;
    extern "tk" fn canvas_line(c: i32, points_ptr: [*]const f64, points_count: usize) i32;
    extern "tk" fn canvas_text(c: i32, x: f64, y: f64, value_ptr: [*]const u8, value_len: usize) i32;
    extern "tk" fn canvas_find_closest(c: i32, x: f64, y: f64) i32;
    extern "tk" fn item_set_id(c: i32, i: i32, id_ptr: [*]const u8, id_len: usize) void;
    extern "tk" fn item_coords_set(c: i32, i: i32, points_ptr: [*]const f64, points_count: usize) void;
    extern "tk" fn item_coords_get(c: i32, i: i32, out_ptr: [*]f64, out_cap: usize) i32;
    extern "tk" fn item_move(c: i32, i: i32, dx: f64, dy: f64) void;
    extern "tk" fn item_set_str(c: i32, i: i32, o: i32, value_ptr: [*]const u8, value_len: usize) void;
    extern "tk" fn item_set_int(c: i32, i: i32, o: i32, value: i32) void;
    extern "tk" fn item_set_f64(c: i32, i: i32, o: i32, value: f64) void;
    extern "tk" fn item_set_color(c: i32, i: i32, o: i32, value: i32) void;
    extern "tk" fn item_get_str(c: i32, i: i32, o: i32, out_ptr: [*]u8, out_cap: usize) i32;
    extern "tk" fn item_delete(c: i32, i: i32) void;
    extern "tk" fn item_raise(c: i32, i: i32) void;
    extern "tk" fn item_lower(c: i32, i: i32) void;
    extern "tk" fn item_bind(c: i32, i: i32, e: i32, callback: i32) void;
    extern "tk" fn call(words_ptr: [*]const u8, words_len: usize, out_ptr: [*]u8, out_cap: usize) i32;
    extern "tk" fn result(out_ptr: [*]u8, out_cap: usize) i32;
    extern "tk" fn log(message_ptr: [*]const u8, message_len: usize) void;
};

/// The main window.
pub fn root() Widget {
    return @fromBackingInt(imp.root());
}

pub fn frame(parent: Widget) Widget {
    return @fromBackingInt(imp.frame(@backingInt(parent)));
}

pub fn label(parent: Widget) Widget {
    return @fromBackingInt(imp.label(@backingInt(parent)));
}

pub fn button(parent: Widget) Widget {
    return @fromBackingInt(imp.button(@backingInt(parent)));
}

pub fn entry(parent: Widget) Widget {
    return @fromBackingInt(imp.entry(@backingInt(parent)));
}

pub fn checkbutton(parent: Widget) Widget {
    return @fromBackingInt(imp.checkbutton(@backingInt(parent)));
}

pub fn radiobutton(parent: Widget) Widget {
    return @fromBackingInt(imp.radiobutton(@backingInt(parent)));
}

pub fn scale(parent: Widget) Widget {
    return @fromBackingInt(imp.scale(@backingInt(parent)));
}

pub fn listbox(parent: Widget) Widget {
    return @fromBackingInt(imp.listbox(@backingInt(parent)));
}

pub fn text(parent: Widget) Widget {
    return @fromBackingInt(imp.text(@backingInt(parent)));
}

pub fn canvas(parent: Widget) Widget {
    return @fromBackingInt(imp.canvas(@backingInt(parent)));
}

pub fn toplevel(parent: Widget) Widget {
    return @fromBackingInt(imp.toplevel(@backingInt(parent)));
}

pub fn scrollbar(parent: Widget) Widget {
    return @fromBackingInt(imp.scrollbar(@backingInt(parent)));
}

/// Destroys a widget and frees its handle and the handles of the widgets in it.
pub fn destroy(w: Widget) void {
    imp.destroy(@backingInt(w));
}

/// Gives a widget a name for check scripts and tools.
pub fn setId(w: Widget, id: []const u8) void {
    imp.set_id(@backingInt(w), id.ptr, id.len);
}

pub fn setStr(w: Widget, o: Opt, value: []const u8) void {
    imp.set_str(@backingInt(w), @backingInt(o), value.ptr, value.len);
}

/// Sets a number, or the case of the enum of the option.
pub fn setInt(w: Widget, o: Opt, value: i32) void {
    imp.set_int(@backingInt(w), @backingInt(o), value);
}

pub fn setF64(w: Widget, o: Opt, value: f64) void {
    imp.set_f64(@backingInt(w), @backingInt(o), value);
}

pub fn setBool(w: Widget, o: Opt, value: bool) void {
    imp.set_bool(@backingInt(w), @backingInt(o), @intFromBool(value));
}

pub fn setColor(w: Widget, o: Opt, value: u32) void {
    imp.set_color(@backingInt(w), @backingInt(o), @bitCast(value));
}

/// Sets the option `textvariable` or `variable`.
pub fn setVar(w: Widget, o: Opt, v: Variable) void {
    imp.set_var(@backingInt(w), @backingInt(o), @backingInt(v));
}

pub fn setFont(w: Widget, f: Font) void {
    imp.set_font(@backingInt(w), @backingInt(f));
}

pub fn getStr(w: Widget, o: Opt, out: []u8) []u8 {
    return out[0..@min(out.len, @as(usize, @intCast(imp.get_str(@backingInt(w), @backingInt(o), out.ptr, out.len))))];
}

pub fn getInt(w: Widget, o: Opt) i32 {
    return imp.get_int(@backingInt(w), @backingInt(o));
}

pub fn getF64(w: Widget, o: Opt) f64 {
    return imp.get_f64(@backingInt(w), @backingInt(o));
}

pub fn getBool(w: Widget, o: Opt) bool {
    return imp.get_bool(@backingInt(w), @backingInt(o)) != 0;
}

/// Sets the command of a button, a checkbutton, a radiobutton, or a scale.
pub fn onCommand(w: Widget, callback: Callback) void {
    imp.on_command(@backingInt(w), @intCast(@intFromPtr(callback)));
}

pub fn bind(w: Widget, e: EventKind, callback: Callback) void {
    imp.bind(@backingInt(w), @backingInt(e), @intCast(@intFromPtr(callback)));
}

/// Binds a key by its keysym, such as Return. With `stop`, no later binding of the key runs.
pub fn bindKey(w: Widget, key: []const u8, callback: Callback, stop: bool) void {
    imp.bind_key(@backingInt(w), key.ptr, key.len, @intCast(@intFromPtr(callback)), @intFromBool(stop));
}

/// Binds a Tk event pattern, such as <Control-z>, for an event that event-kind does not have.
pub fn bindSequence(w: Widget, sequence: []const u8, callback: Callback, stop: bool) void {
    imp.bind_sequence(@backingInt(w), sequence.ptr, sequence.len, @intCast(@intFromPtr(callback)), @intFromBool(stop));
}

/// Calls the callback one time after a count of milliseconds.
pub fn after(ms: i32, callback: Callback) Timer {
    return @fromBackingInt(imp.after(ms, @intCast(@intFromPtr(callback))));
}

pub fn afterCancel(t: Timer) void {
    imp.after_cancel(@backingInt(t));
}

/// The fields of the event of the callback that runs.
pub fn eventX() i32 {
    return imp.event_x();
}

pub fn eventY() i32 {
    return imp.event_y();
}

pub fn eventRootX() i32 {
    return imp.event_root_x();
}

pub fn eventRootY() i32 {
    return imp.event_root_y();
}

pub fn eventButton() i32 {
    return imp.event_button();
}

pub fn eventDelta() i32 {
    return imp.event_delta();
}

/// The keysym of a key event.
pub fn eventKey(out: []u8) []u8 {
    return out[0..@min(out.len, @as(usize, @intCast(imp.event_key(out.ptr, out.len))))];
}

pub fn pack(w: Widget, s: Side, f: Fill, expand: bool, padx: i32, pady: i32) void {
    imp.pack(@backingInt(w), @backingInt(s), @backingInt(f), @intFromBool(expand), padx, pady);
}

pub fn grid(w: Widget, row: i32, column: i32, rowspan: i32, columnspan: i32, sticky: i32, padx: i32, pady: i32) void {
    imp.grid(@backingInt(w), row, column, rowspan, columnspan, sticky, padx, pady);
}

pub fn gridColumnconfigure(parent: Widget, index: i32, weight: i32) void {
    imp.grid_columnconfigure(@backingInt(parent), index, weight);
}

pub fn gridRowconfigure(parent: Widget, index: i32, weight: i32) void {
    imp.grid_rowconfigure(@backingInt(parent), index, weight);
}

/// Places a widget at a point of its parent. A width or a height of 0 keeps the natural size.
pub fn place(w: Widget, x: i32, y: i32, width: i32, height: i32) void {
    imp.place(@backingInt(w), x, y, width, height);
}

pub fn focus(w: Widget) void {
    imp.focus(@backingInt(w));
}

/// Handles the pending events and draws.
pub fn update() void {
    imp.update();
}

pub fn windowTitle(w: Widget, title: []const u8) void {
    imp.window_title(@backingInt(w), title.ptr, title.len);
}

pub fn windowGeometry(w: Widget, width: i32, height: i32) void {
    imp.window_geometry(@backingInt(w), width, height);
}

pub fn entryGet(w: Widget, out: []u8) []u8 {
    return out[0..@min(out.len, @as(usize, @intCast(imp.entry_get(@backingInt(w), out.ptr, out.len))))];
}

pub fn entrySet(w: Widget, value: []const u8) void {
    imp.entry_set(@backingInt(w), value.ptr, value.len);
}

pub fn entryInsert(w: Widget, index: i32, value: []const u8) void {
    imp.entry_insert(@backingInt(w), index, value.ptr, value.len);
}

pub fn entryDelete(w: Widget, first: i32, last: i32) void {
    imp.entry_delete(@backingInt(w), first, last);
}

pub fn entrySelect(w: Widget, first: i32, last: i32) void {
    imp.entry_select(@backingInt(w), first, last);
}

pub fn entryCursor(w: Widget, index: i32) void {
    imp.entry_cursor(@backingInt(w), index);
}

pub fn listboxInsert(w: Widget, index: i32, value: []const u8) void {
    imp.listbox_insert(@backingInt(w), index, value.ptr, value.len);
}

pub fn listboxDelete(w: Widget, first: i32, last: i32) void {
    imp.listbox_delete(@backingInt(w), first, last);
}

/// The first selected index, or -1.
pub fn listboxSelection(w: Widget) i32 {
    return imp.listbox_selection(@backingInt(w));
}

pub fn listboxSize(w: Widget) i32 {
    return imp.listbox_size(@backingInt(w));
}

/// Adds text at the end.
pub fn textInsert(w: Widget, value: []const u8) void {
    imp.text_insert(@backingInt(w), value.ptr, value.len);
}

pub fn textGet(w: Widget, out: []u8) []u8 {
    return out[0..@min(out.len, @as(usize, @intCast(imp.text_get(@backingInt(w), out.ptr, out.len))))];
}

/// Deletes all the text.
pub fn textDelete(w: Widget) void {
    imp.text_delete(@backingInt(w));
}

pub fn scaleGet(w: Widget) f64 {
    return imp.scale_get(@backingInt(w));
}

pub fn scaleSet(w: Widget, value: f64) void {
    imp.scale_set(@backingInt(w), value);
}

/// Connects a scrollbar and the view of a widget.
pub fn scrollbarAttach(bar: Widget, target: Widget, vertical: bool) void {
    imp.scrollbar_attach(@backingInt(bar), @backingInt(target), @intFromBool(vertical));
}

pub fn variableNew() Variable {
    return @fromBackingInt(imp.variable_new());
}

pub fn variableSet(v: Variable, value: []const u8) void {
    imp.variable_set(@backingInt(v), value.ptr, value.len);
}

pub fn variableGet(v: Variable, out: []u8) []u8 {
    return out[0..@min(out.len, @as(usize, @intCast(imp.variable_get(@backingInt(v), out.ptr, out.len))))];
}

pub fn variableFree(v: Variable) void {
    imp.variable_free(@backingInt(v));
}

pub fn fontNew(family: []const u8, size: i32, bold: bool) Font {
    return @fromBackingInt(imp.font_new(family.ptr, family.len, size, @intFromBool(bold)));
}

pub fn fontFree(f: Font) void {
    imp.font_free(@backingInt(f));
}

pub fn canvasRect(c: Widget, x1: f64, y1: f64, x2: f64, y2: f64) Item {
    return @fromBackingInt(imp.canvas_rect(@backingInt(c), x1, y1, x2, y2));
}

pub fn canvasOval(c: Widget, x1: f64, y1: f64, x2: f64, y2: f64) Item {
    return @fromBackingInt(imp.canvas_oval(@backingInt(c), x1, y1, x2, y2));
}

pub fn canvasLine(c: Widget, points: []const f64) Item {
    return @fromBackingInt(imp.canvas_line(@backingInt(c), points.ptr, points.len));
}

pub fn canvasText(c: Widget, x: f64, y: f64, value: []const u8) Item {
    return @fromBackingInt(imp.canvas_text(@backingInt(c), x, y, value.ptr, value.len));
}

/// The top item that is nearest to a point, or 0.
pub fn canvasFindClosest(c: Widget, x: f64, y: f64) Item {
    return @fromBackingInt(imp.canvas_find_closest(@backingInt(c), x, y));
}

/// Gives an item a name for check scripts and tools.
pub fn itemSetId(c: Widget, i: Item, id: []const u8) void {
    imp.item_set_id(@backingInt(c), @backingInt(i), id.ptr, id.len);
}

pub fn itemCoordsSet(c: Widget, i: Item, points: []const f64) void {
    imp.item_coords_set(@backingInt(c), @backingInt(i), points.ptr, points.len);
}

pub fn itemCoordsGet(c: Widget, i: Item, out: []f64) []f64 {
    return out[0..@min(out.len, @as(usize, @intCast(imp.item_coords_get(@backingInt(c), @backingInt(i), out.ptr, out.len))))];
}

pub fn itemMove(c: Widget, i: Item, dx: f64, dy: f64) void {
    imp.item_move(@backingInt(c), @backingInt(i), dx, dy);
}

pub fn itemSetStr(c: Widget, i: Item, o: Opt, value: []const u8) void {
    imp.item_set_str(@backingInt(c), @backingInt(i), @backingInt(o), value.ptr, value.len);
}

pub fn itemSetInt(c: Widget, i: Item, o: Opt, value: i32) void {
    imp.item_set_int(@backingInt(c), @backingInt(i), @backingInt(o), value);
}

pub fn itemSetF64(c: Widget, i: Item, o: Opt, value: f64) void {
    imp.item_set_f64(@backingInt(c), @backingInt(i), @backingInt(o), value);
}

pub fn itemSetColor(c: Widget, i: Item, o: Opt, value: u32) void {
    imp.item_set_color(@backingInt(c), @backingInt(i), @backingInt(o), @bitCast(value));
}

pub fn itemGetStr(c: Widget, i: Item, o: Opt, out: []u8) []u8 {
    return out[0..@min(out.len, @as(usize, @intCast(imp.item_get_str(@backingInt(c), @backingInt(i), @backingInt(o), out.ptr, out.len))))];
}

pub fn itemDelete(c: Widget, i: Item) void {
    imp.item_delete(@backingInt(c), @backingInt(i));
}

pub fn itemRaise(c: Widget, i: Item) void {
    imp.item_raise(@backingInt(c), @backingInt(i));
}

pub fn itemLower(c: Widget, i: Item) void {
    imp.item_lower(@backingInt(c), @backingInt(i));
}

pub fn itemBind(c: Widget, i: Item, e: EventKind, callback: Callback) void {
    imp.item_bind(@backingInt(c), @backingInt(i), @backingInt(e), @intCast(@intFromPtr(callback)));
}

/// Runs a Tk command from a list of words. No word goes through the Tcl parser.
pub fn call(words: []const []const u8, out: []u8) []u8 {
    const buf = packWords(words);
    defer std.heap.wasm_allocator.free(buf);
    return out[0..@min(out.len, @as(usize, @intCast(imp.call(buf.ptr, buf.len, out.ptr, out.len))))];
}

/// The full text of the last string result.
pub fn result(out: []u8) []u8 {
    return out[0..@min(out.len, @as(usize, @intCast(imp.result(out.ptr, out.len))))];
}

/// Writes a line to the standard error of the host.
pub fn log(message: []const u8) void {
    imp.log(message.ptr, message.len);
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
