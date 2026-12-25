#!/bin/sh
# Builds the plugins with a panel, with Zig 0.17: ./build.sh OUT. OUT gets NAME.wasm.
# With no OUT, the modules of test/app/guest, which are in the repository, so the tests
# need only the program ztk.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
out=${1:-$here/../test/app/guest}
mkdir -p "$out"
build() {
    zig build-exe -target wasm32-freestanding -fno-entry -rdynamic -O ReleaseSmall "-femit-bin=$out/$1.wasm" \
        --dep kit "-Mroot=$2" "-Mkit=$here/kit/kit.zig"
}
build wind "$here/wind/main.zig"
[ $# -gt 0 ] || build bad "$here/../test/app/guest/bad.zig"
