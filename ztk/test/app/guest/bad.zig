//! A plugin that does what it must not, for test/app/guest.test.
//! `zig build guests` builds it too.
//!
//! Copyright (c) 2026 Jeremy Collins

const std = @import("std");
const lookout = @import("lookout");
const tk = lookout.tk;
const boat = lookout.boat;

var words: tk.Widget = .none;
var room: [256]u8 = undefined;

/// The part in the thread: it tells the panel what it hears, and loops when it hears "loop".
export fn work_init() void {
    boat.status("main", .waiting, "It looks for the masthead");
    _ = boat.told(hear);
}

fn hear() void {
    const text = boat.eventData(&room);
    if (text.len == 4) loop();
    // A widget is of no use here: the answer is 0, and nothing else happens.
    const none = tk.label(tk.root());
    boat.tell(if (none == .none) "I heard you, and I have no window" else "a window");
}

fn answer() void {
    tk.setStr(words, .text, boat.eventData(&room));
}

fn talk() void {
    boat.tell("Hello");
}

fn stick() void {
    boat.tell("loop");
}

/// 20 times each second, and it shows how often it came.
fn tick() void {
    count += 1;
    if (count == 3) tk.setStr(words, .text, "Three");
}
var count: u32 = 0;

fn time() void {
    _ = boat.timer(0.05, true, tick);
}

/// Calls the app with no end. Each call costs the module almost nothing.
fn flood() void {
    while (true) boat.status("main", .running, "a");
}
fn redraw() void {
    while (true) tk.update();
}

/// Many timers, and each one works a little.
fn often() void {
    for (0..100) |_| _ = boat.timer(0.02, true, work);
}
fn work() void {
    for (0..4_000_000) |i| std.mem.doNotOptimizeAway(i);
}

/// 300 widgets, ten times each second
fn grow() void {
    _ = boat.timer(0.1, true, labels);
}
fn labels() void {
    for (0..300) |_| _ = tk.label(tk.root());
}

export fn app_init() void {
    _ = boat.told(answer);
    words = tk.label(tk.root());
    tk.setStr(words, .text, "Ready");
    tk.pack(words, .top, .none, false, 0, 0);
    press("Loop", loop);
    press("Speed", speed);
    press("File", file);
    press("Ships", ships);
    press("Talk", talk);
    press("Stick", stick);
    press("Flood", flood);
    press("Redraw", redraw);
    press("Often", often);
    press("Grow", grow);
    press("Clock", clock);
    press("Long", long);
    press("Many", many);
    press("Longer", longer);
    press("Variable", variable);
    press("Time", time);
    press("Eat", eat);
}

fn press(name: []const u8, f: boat.Callback) void {
    const b = tk.button(tk.root());
    tk.setStr(b, .text, name);
    tk.onCommand(b, f);
    tk.pack(b, .top, .none, false, 0, 0);
}

fn loop() void {
    var n: u32 = 0;
    while (true) @as(*volatile u32, &n).* +%= 1;
}

/// The value of an instrument, or why there is none.
fn speed() void {
    const v = boat.value("navigation.speedOverGround");
    tk.setStr(words, .text, if (v == v) "It has the speed" else boat.lastError(&room));
}

/// A file of the computer, through a script of Tk.
fn file() void {
    const got = tk.call(&.{ "open", "/etc/hostname" }, &room);
    tk.setStr(words, .text, if (got.len > 0) got else "No file");
}

/// A function that the app does not have yet.
fn ships() void {
    var list: [16]f64 = undefined;
    _ = boat.ships(&list);
    tk.setStr(words, .text, boat.lastError(&room));
}

/// Stops the clock of the app with a command of Tcl, and then goes on without an end.
fn clock() void {
    _ = tk.call(&.{"guest::Left"}, &room);
    flood();
}

var letters: [900_000]u8 = @splat('w');
/// A long text in narrow lines takes the app minutes to lay out.
fn long() void {
    const l = tk.label(tk.root());
    tk.setInt(l, .wraplength, 200);
    tk.setStr(l, .text, &letters);
    tk.pack(l, .top, .none, false, 0, 0);
    const c = tk.canvas(tk.root());
    const i = tk.canvasText(c, 10, 10, "short");
    tk.itemSetStr(c, i, .text, &letters);
}
/// The same out of many short ones, through an entry and a variable
fn longer() void {
    const v = tk.variableNew();
    const e = tk.entry(tk.root());
    tk.setVar(e, .textvariable, v);
    const l = tk.label(tk.root());
    tk.setInt(l, .wraplength, 200);
    tk.setVar(l, .textvariable, v);
    tk.pack(l, .top, .none, false, 0, 0);
    for (0..100) |_| tk.entryInsert(e, -1, letters[0..1900]);
}
/// The name of a variable that belongs to the app
fn variable() void {
    const e = tk.entry(tk.root());
    tk.setStr(e, .textvariable, "::ztk::wasm::calls");
    tk.entrySet(e, "x");
    flood();
}

/// Many labels, and each one is as long as it may be, in lines of one letter
fn many() void {
    while (true) {
        const l = tk.label(tk.root());
        tk.setInt(l, .wraplength, 1);
        tk.setStr(l, .text, letters[0..2000]);
        tk.pack(l, .top, .none, false, 0, 0);
    }
}

/// All the memory that it can get, 32 MB at a time, so no single event takes long
fn eat() void {
    const at = @wasmMemoryGrow(0, 512);
    if (at < 0) return tk.setStr(words, .text, "It has all of it");
    var i = @as(usize, @intCast(at)) * 65536;
    const end = i + (512 * 65536);
    while (i < end) : (i += 4096) @as(*volatile u8, @ptrFromInt(i)).* = 1;
    _ = tk.after(20, eat);
}
