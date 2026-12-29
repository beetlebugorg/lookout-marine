#!/bin/sh
# The charts of a store of our own, with the real core and a server on this device. The
# core has the store and its key from the build, so this needs a program of its own:
#
#   zig build lib plugins -Dchart-store=http://store.test -Dchart-store-test \
#       -Dchart-store-root=5b6489c9c7fd0dcf50545e7c164886ef40491ec06c7f1b123041797e8117535e
#   test/core/store.sh zig-out/bin/lookout
#
# The root key above is the public half of 32 times the letter r. Everybody has it.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
mkdir "$t/www"
python3 "$here/store.py" "$here/../../../test/cells" "$t" &
server=$!
trap 'kill $server; rm -rf "$t"' EXIT
while [ ! -f "$t/port" ]; do sleep 0.1; done
export HOME=$t/home XDG_CONFIG_HOME=$t/home/config XDG_DATA_HOME=$t/home/data XDG_CACHE_HOME=$t/home/cache ZTK_HEADLESS="${ZTK_HEADLESS-1}"
for start in first offline update after; do
    rm -f "$t/log"
    "$1" "$here/store.tcl" "$t" $start
done
