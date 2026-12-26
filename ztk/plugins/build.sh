#!/bin/sh
# Builds the plugins with a panel, with Zig 0.17: ./build.sh OUT. OUT gets NAME.wasm.
# With no OUT it writes the modules of the repository: the ones of the app in app/guests,
# and the bad one of the tests. The app and its tests need no Zig for them then.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
build() {
    zig build-exe -target wasm32-freestanding -fno-entry -rdynamic -O ReleaseSmall "-femit-bin=$1/$2.wasm" \
        --dep kit --dep lk2=nav "-Mroot=$3" "-Mkit=$here/kit/kit.zig" "-Mnav=$here/../../plugins/common/nav.zig"
}
app=${1:-$here/../app/guests}
mkdir -p "$app"
for name in laylines wind; do build "$app" $name "$here/$name/main.zig"; done
# These share files with version 1, which stay where they are until it goes.
for name in nmea0183 signalk ownship ais; do build "$app" $name "$here/../../plugins/$name/work.zig"; done
[ $# -gt 0 ] || build "$here/../test/app/guest" bad "$here/../test/app/guest/bad.zig"
