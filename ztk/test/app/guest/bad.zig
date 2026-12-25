//! A plugin that does what it must not, for test/app/guest.test.
//! `plugins/build.sh` builds it too.
//!
//! Copyright (c) 2026 Jeremy Collins

const kit = @import("kit");
const tk = kit.tk;
const boat = kit.boat;

var words: tk.Widget = .none;
var room: [256]u8 = undefined;

export fn app_init() void {
    words = tk.label(tk.root());
    tk.setStr(words, .text, "Ready");
    tk.pack(words, .top, .none, false, 0, 0);
    press("Loop", loop);
    press("Speed", speed);
    press("File", file);
    press("Ships", ships);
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
