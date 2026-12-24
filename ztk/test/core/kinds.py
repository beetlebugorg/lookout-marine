"""The kinds of files that a person adds, for test/core/kinds.sh:

    kinds.py DIR US5MD1MC.000 FOLDER_WITH_CELLS

DIR/cell/US5MD1MC.000 is the cell. DIR/updated has the same cell and an update,
which deletes its first buoy. DIR/set.zip is an exchange set. It prints the place
of that buoy, as LON LAT."""
import os, struct, sys, zipfile

to, cell, cells = sys.argv[1:]
data = open(cell, "rb").read()


def records(b):
    at = 0
    while at < len(b):
        n = int(b[at:at + 5])
        yield b[at:at + n]
        at += n


def fields(r):
    """TAG to (the offset in the record, the length)"""
    base = int(r[12:17])
    size, place, tag = int(chr(r[20])), int(chr(r[21])), int(chr(r[23]))
    out, at = {}, 24
    while r[at] != 0x1E:
        t = r[at:at + tag].decode()
        n = int(r[at + tag:at + tag + size])
        p = int(r[at + tag + size:at + tag + size + place])
        out.setdefault(t, (base + p, n))
        at += tag + size + place
    return out


head, *rest = records(data)
first = rest[0]
buoy, points, factor = None, {}, 10000000
for r in rest:
    f = fields(r)
    if "FRID" in f and buoy is None:
        p = f["FRID"][0]
        if struct.unpack_from("<H", r, p + 7)[0] == 17:  # BOYLAT
            buoy = r
    if "DSPM" in f:
        factor = struct.unpack_from("<I", r, f["DSPM"][0] + 16)[0]
    if "VRID" in f and "SG2D" in f:
        points[r[f["VRID"][0]:f["VRID"][0] + 5]] = struct.unpack_from("<ii", r, f["SG2D"][0])

f = fields(buoy)
lat, lon = points[buoy[f["FSPT"][0]:f["FSPT"][0] + 5]]
print(lon / factor, lat / factor)

# The update: the head, the name of the data set with its number 1, and the
# record of the buoy with the word "delete".
name = bytearray(first)
p = fields(first)["DSID"][0]
name[p + 5] = 2
words = bytes(name[p + 7:]).split(b"\x1f")
at = p + 7 + len(words[0]) + 1 + len(words[1]) + 1
assert len(words[2]) == 1, words[:3]
name[at] = ord("1")
name = name.replace(b".000", b".001")
gone = bytearray(buoy)
p = f["FRID"][0]
struct.pack_into("<HB", gone, p + 9, struct.unpack_from("<H", gone, p + 9)[0] + 1, 2)

os.mkdir(f"{to}/cell")
os.mkdir(f"{to}/updated")
for folder in ("cell", "updated"):
    open(f"{to}/{folder}/US5MD1MC.000", "wb").write(data)
open(f"{to}/updated/US5MD1MC.001", "wb").write(head + name + gone)
with zipfile.ZipFile(f"{to}/set.zip", "w", zipfile.ZIP_DEFLATED) as z:
    for n in ("US3CU1EF", "US4TE3W0", "US5OR2XF"):
        z.write(f"{cells}/{n}.000", f"ENC_ROOT/{n}/{n}.000")
