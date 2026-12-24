# A font of the system for names in a script that the font of the chart does not
# have, such as Japanese. The core draws Latin, Greek, and Cyrillic by itself.
#
# This searches the folders of the fonts, and the core says which file it can
# draw with. A system that is asked for a font can name one that the core cannot
# read: on a Mac it is PingFang.

namespace eval font {
    # A letter of the script of a language. A name with no language is mostly
    # Chinese.
    variable letters {
        und 汉 zho 汉 chi 汉 yue 汉 jpn あ kor 한 ara ع fas ک per ک urd ک heb א tha ก
        hin अ ben অ tam அ tel అ kan ಅ mal അ guj અ pan ਅ sin අ khm ក lao ກ mya က bur က
        kat ა geo ა hye ա arm ա amh አ iku ᐃ vie ế rus Ж ukr Ї bul Ж ell Ω
    }
    # Of all systems: a folder that is not there has no files.
    variable folders {/System/Library/Fonts /Library/Fonts C:/Windows/Fonts /system/fonts /usr/share/fonts /usr/local/share/fonts}
    # The file for each letter that was searched, and the file in use
    variable found {}
    variable now ""
}

# The language that the person chose goes first.
proc font::Choose {} {
    variable letters
    variable now
    set file ""
    foreach code [list [::lookout::mariner get language] {*}[::lookout::mariner languages]] {
        if {![dict exists $letters $code]} continue
        set file [For [dict get $letters $code]]
        if {$file ne ""} break
    }
    if {$file ne $now} { ::lookout::font use [set now $file] }
}

# The file for a letter. It is empty when the chart needs none or there is none.
proc font::For {letter} {
    variable found
    variable folders
    if {![dict exists $found $letter]} {
        set file ""
        if {![::lookout::font has $letter]} {
            foreach f [Sorted [concat {*}[lmap d $folders { Files $d }]]] {
                if {[::lookout::font has $letter $f]} { set file $f; break }
            }
        }
        dict set found $letter $file
    }
    return [dict get $found $letter]
}

# The fonts in a folder and in the ones in it. A folder that the system does not
# show has none.
proc font::Files {folder {deep 0}} {
    if {[catch {
        set out [glob -nocomplain -directory $folder *.{ttf,otf,ttc,otc,TTF,OTF,TTC,OTC}]
        set in [glob -nocomplain -directory $folder -types d *]
    }]} return
    if {$deep < 5} { foreach d $in { lappend out {*}[Files $d [expr {$deep + 1}]] } }
    return $out
}

# The best goes first: a plain face for a screen. A font of points and the last
# help of a system go last.
proc font::Sorted {files} {
    lmap x [lsort [lmap f $files {
        set name [string map {sansserif sans} [string tolower [file tail $f]]]
        set n 0
        foreach w {bold black heavy italic oblique thin light serif mincho mono condensed song ming} { incr n [string match *$w* $name] }
        foreach w {unifont lastresort fallback} { incr n [expr {8 * [string match *$w* $name]}] }
        list [format %02d $n] $f
    }]] { lindex $x 1 }
}
