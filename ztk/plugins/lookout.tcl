# Writes the Zig module of a plugin from its two interfaces:
#
#   ztk --headless --allow file,channels lookout.tcl TK.WIT     lookout/tk.zig, lookout/boat.zig
#
# TK.WIT is src/library/wasm/tk.wit of ztk. A function of a WIT file gets its
# comment, its types, and a name in the way of Zig. A handle is a type of its own,
# so a widget is no item. A callback is a function of Zig: its address is the number
# that the host gives back.

proc camel {name} { set out ""; foreach w [split $name -] { append out [expr {$out eq "" ? $w : [string totitle $w]}] }; return $out }
proc title {name} { set n [camel $name]; return [string toupper [string index $n 0]][string range $n 1 end] }
proc word {name} { set n [string map {- _} $name]; return [expr {$n in {error align var const fn type struct enum test and or} ? "@\"$n\"" : $n}] }

proc write {file out} {
    set f [open $file]; fconfigure $f -encoding utf-8; set text [read $f]; close $f
    regexp {interface\s+([\w-]+)\s*\{} $text -> module
    set text [string range $text [string first "interface $module \{" $text] end]
    set code [regsub -all -line {//.*$} $text ""]
    set kinds {s32 s32 u32 u32 f64 f64 bool bool string string list<string> words list<u8> bytes list<f64> f64s}
    set head "//! The interface `$module` for Zig. Written by lookout.tcl from [file tail $file]: do not edit.\n\n"
    append head {const std = @import("std");} "\n\n"
    foreach {- name type} [regexp -all -inline {type\s+([\w-]+)\s*=\s*([\w<>-]+)\s*;} $code] {
        if {$name eq "callback"} { dict set kinds callback callback; continue }
        if {$type eq "s32"} {
            append head "pub const [title $name] = enum(i32) { none = 0, _ };\n"
            dict set kinds $name [list case $name]
        } else { dict set kinds $name $type }
    }
    append head "pub const Callback = *const fn () void;\n\n"
    foreach {- name cases} [regexp -all -inline {enum\s+([\w-]+)\s*\{([^\}]*)\}} $code] {
        set all {}
        foreach c [split $cases ,] { if {[string trim $c] ne ""} { lappend all [word [string trim $c]] } }
        append head "pub const [title $name] = enum(i32) { [join $all {, }] };\n"
        dict set kinds $name [list case $name]
    }
    set imports ""; set body ""; set doc ""
    set names [lmap {- name} [regexp -all -inline {([\w-]+)\s*:\s*func\M} $code] { set name }]
    foreach line [split $text \n] {
        set line [string trim $line]
        if {[string match "// ----*" $line]} { set doc ""; continue }
        if {[string match "//*" $line]} { append doc "/// [string trim [string range $line 2 end]]\n"; continue }
        if {![regexp {^([\w-]+)\s*:\s*func\s*\(([^)]*)\)\s*(->\s*([\w<>-]+))?\s*;} $line -> name params - result]} { set doc ""; continue }
        set core {}; set zig {}; set give {}; set pre ""
        foreach p [split $params ,] {
            if {[string trim $p] eq ""} continue
            regexp {([\w-]+)\s*:\s*([\w<>-]+)} $p -> v type
            # Zig lets no parameter have the name of a function of the file.
            if {[string map {_ -} $v] in $names} { append v _in }
            set v [word $v]
            # tk.wit has no type for a callback, and calls each one so.
            set kind [expr {$v eq "callback" ? "callback" : [dict get $kinds $type]}]
            switch -- [lindex $kind 0] {
                s32      { lappend core "$v: i32"; lappend zig "$v: i32"; lappend give $v }
                u32      { lappend core "$v: i32"; lappend zig "$v: u32"; lappend give "@bitCast($v)" }
                f64      { lappend core "$v: f64"; lappend zig "$v: f64"; lappend give $v }
                bool     { lappend core "$v: i32"; lappend zig "$v: bool"; lappend give "@intFromBool($v)" }
                case     { lappend core "$v: i32"; lappend zig "$v: [title [lindex $kind 1]]"; lappend give "@backingInt($v)" }
                callback { lappend core "$v: i32"; lappend zig "$v: Callback"; lappend give "@intCast(@intFromPtr($v))" }
                string - bytes {
                    lappend core "${v}_ptr: \[*\]const u8" "${v}_len: usize"; lappend zig "$v: \[\]const u8"; lappend give "$v.ptr" "$v.len"
                }
                f64s     { lappend core "${v}_ptr: \[*\]const f64" "${v}_count: usize"; lappend zig "$v: \[\]const f64"; lappend give "$v.ptr" "$v.len" }
                words    {
                    lappend core "${v}_ptr: \[*\]const u8" "${v}_len: usize"; lappend zig "$v: \[\]const \[\]const u8"
                    append pre "    const buf = packWords($v);\n    defer std.heap.wasm_allocator.free(buf);\n"
                    lappend give buf.ptr buf.len
                }
            }
        }
        set kind [expr {$result eq "" ? "" : [dict get $kinds $result]}]
        set import [string map {- _} $name]
        set ret i32
        switch -- [lindex $kind 0] {
            ""   { set ret void; set type void; set wrap "%s" }
            s32  { set type i32; set wrap "return %s" }
            u32  { set type u32; set wrap "return @bitCast(%s)" }
            f64  { set ret f64; set type f64; set wrap "return %s" }
            bool { set type bool; set wrap "return %s != 0" }
            case { set type [title [lindex $kind 1]]; set wrap "return @fromBackingInt(%s)" }
            default {
                # The host writes into the room that the plugin gives, and the plugin
                # gets the part with the result.
                set room [expr {$kind eq "f64s" ? "\[\]f64" : "\[\]u8"}]
                lappend core "out_ptr: \[*\][string range $room 2 end]" "out_cap: usize"
                lappend zig "out: $room"; lappend give out.ptr out.len
                set got "out\[0..@min(out.len, @as(usize, @intCast(%s)))\]"
                set type $room
                set wrap "return $got"
                if {$kind eq "words"} { set type Words; set wrap "return .{ .rest = $got }" }
            }
        }
        append imports "    extern \"$module\" fn ${import}([join $core {, }]) $ret;\n"
        set call "imp.${import}([join $give {, }])"
        append body "\n${doc}pub fn [word [camel $name]]([join $zig {, }]) $type {\n$pre    [string map [list %s $call] $wrap];\n}\n"
        set doc ""
    }
    append head "\nconst imp = struct {\n$imports};\n"
    if {[string first "packWords(" $body] >= 0} {
        append body {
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
}
    } else { set head [string map [list "const std = @import(\"std\");\n\n" ""] $head] }
    set f [open $out w]; fconfigure $f -encoding utf-8; puts -nonewline $f $head$body; close $f
}

set here [file dirname [file normalize [info script]]]
write [lindex $argv 0] [file join $here lookout tk.zig]
write [file join $here .. app guests lookout.wit] [file join $here lookout boat.zig]
