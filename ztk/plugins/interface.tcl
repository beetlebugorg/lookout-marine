# The two interfaces of a plugin as lines, for plugins/interface.txt:
#     ztk --headless --allow file,channels plugins/interface.tcl        prints the lines
# One line is one type, one case of an enum, or one function. A case has its number, as a
# module has only that. test/app/guide.test compares the lines with those of the file.
namespace eval interface {}
proc interface::Wit {text} {
    set text [string range $text [string first "interface lookout \{" $text] end]
    set text [regsub -all -line {//.*$} $text ""]
    set lines {}
    foreach {all name type} [regexp -all -inline {type\s+([\w-]+)\s*=\s*([^;]+);} $text] { lappend lines "lookout type $name = $type" }
    foreach {all name cases} [regexp -all -inline {enum\s+([\w-]+)\s*\{([^\}]*)\}} $text] {
        lappend lines {*}[interface::Cases lookout $name [split [string trim $cases " \n,"] ,]]
    }
    foreach {all name type} [regexp -all -inline {([\w-]+)\s*:\s*(func\([^;]*);} $text] { lappend lines "lookout $name: [regsub -all {\s+} $type " "]" }
    return $lines
}
# The window API of ztk: the functions of the module `lookout`, which has their types, and the enums of
# the ztk that runs
proc interface::Tk {module} {
    set lines {}
    dict for {name cases} $::ztk::wasm::enums { if {![string match native_* $name]} { lappend lines {*}[interface::Cases tk $name $cases] } }
    foreach {all function} [regexp -all -inline -line {^    extern "tk" fn (.*);$} $module] { lappend lines "tk $function" }
    return $lines
}
proc interface::Cases {module name cases} {
    set i -1
    return [lmap c $cases { format "%s enum %s %d %s" $module $name [incr i] [string trim $c] }]
}
proc interface::Read {path} { set f [open $path]; fconfigure $f -encoding utf-8; set text [read $f]; close $f; return $text }
# Reads both files of the folder ztk.
proc interface::lines {ztk} {
    # The first use reads the functions of ztk.
    catch { uplevel #0 {ztk::wasm::run -data ""} }
    return [concat [Wit [Read [file join $ztk app/guests/lookout.wit]]] [Tk [Read [file join $ztk plugins/lookout/tk.zig]]]]
}

if {[info exists argv0] && [file tail $argv0] eq [file tail [info script]]} {
    puts [join [interface::lines [file join [file dirname [file normalize [info script]]] ..]] \n]
    exit
}
