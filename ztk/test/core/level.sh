#!/bin/sh
# Makes a wide chart and a fine one of a public cell, and starts level.tcl with both:
#     test/core/level.sh zig-out/bin/lookout
# The fine one has a scale of 1:12,000 and lies 0.01 degrees further south.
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
os.makedirs(f"{to}/cells")
out = bytearray(data)
for name, a, n in records:
    if name == "DSPM":
        struct.pack_into("<I", out, a + 8, 12000)  # CSCL
    step = {"SG2D": 8, "SG3D": 12}.get(name)
    if step:
        for i in range(a, a + n - 1, step):
            struct.pack_into("<i", out, i, struct.unpack_from("<i", out, i)[0] - unit // 100)
open(f"{to}/cells/US3CU1EF.000", "wb").write(data)
open(f"{to}/cells/US5CU1EF.000", "wb").write(out.replace(b"US3CU1EF", b"US5CU1EF"))
P
HOME=$t XDG_CONFIG_HOME=$t/config XDG_DATA_HOME=$t/data XDG_CACHE_HOME=$t/cache ZTK_HEADLESS="${ZTK_HEADLESS-1}" \
    "$1" "$here/level.tcl" "$t/cells"
