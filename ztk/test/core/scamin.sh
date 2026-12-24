#!/bin/sh
# Makes three charts of one public cell, at 24 degrees north where it is, and moved
# to 60 degrees north and south, and starts scamin.tcl with each:
#     test/core/scamin.sh zig-out/bin/lookout
# test/core/sharp.py before it does this on a screen with two pixels for each point.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
python3 -I - "$here/../../../test/cells/US3CU1EF.000" "$t" <<'P'
import os, struct, sys
cell, to = sys.argv[1:]
data = bytearray(open(cell, "rb").read())
# S-57 keeps a place as two whole numbers, YCOO and XCOO, in the fields SG2D and
# (with a depth) SG3D. The unit is in COMF of the field DSPM.
records, at = [], 0
while at < len(data):
    size, base = int(data[at:at + 5]), int(data[at + 12:at + 17])
    length, start, tag = (int(chr(data[at + 20 + i])) for i in (0, 1, 3))
    p = at + 24
    while data[p] != 0x1E:  # the end of the list of fields
        name = data[p:p + tag].decode()
        n, o = int(data[p + tag:p + tag + length]), int(data[p + tag + length:p + tag + length + start])
        # The first record only says what the fields are.
        if at:
            records.append((name, at + base + o, n))
        p += tag + length + start
    at += size
unit = next(struct.unpack_from("<I", data, a + 16)[0] for name, a, n in records if name == "DSPM")
for north in (0, 36, -84):
    out = bytearray(data)
    for name, a, n in records:
        step = {"SG2D": 8, "SG3D": 12}.get(name)
        if not step:
            continue
        for i in range(a, a + n - 1, step):
            struct.pack_into("<i", out, i, struct.unpack_from("<i", out, i)[0] + north * unit)
    os.makedirs(f"{to}/{north}")
    open(f"{to}/{north}/US3CU1EF.000", "wb").write(out)
P
bad=0
for north in 0 36 -84; do
    mkdir "$t/home$north"
    HOME=$t/home$north XDG_CONFIG_HOME=$t/home$north/config XDG_DATA_HOME=$t/home$north/data XDG_CACHE_HOME=$t/home$north/cache ZTK_HEADLESS="${ZTK_HEADLESS-1}" \
        "$1" "$here/scamin.tcl" "$t/$north/US3CU1EF.000" $north || bad=1
done
exit $bad
