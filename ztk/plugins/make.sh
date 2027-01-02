#!/bin/sh
# Builds the plugin in the folder DIR, with Zig 0.17.0: ./make.sh DIR
# DIR has main.zig and manifest.json. It gets plugin.wasm, and the package DIR.lkplug
# beside it when the program `zip` is there.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
dir=$(cd "$1" && pwd)
zig build-exe -target wasm32-freestanding -fno-entry -rdynamic -O ReleaseSmall "-femit-bin=$dir/plugin.wasm" \
    --dep lookout "-Mroot=$dir/main.zig" "-Mlookout=$here/lookout/lookout.zig"
echo "$dir/plugin.wasm"
if command -v zip > /dev/null; then
    rm -f "$dir.lkplug"
    (cd "$dir" && zip -q "$dir.lkplug" manifest.json plugin.wasm)
    echo "$dir.lkplug"
fi
