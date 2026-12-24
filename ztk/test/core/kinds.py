"""The kinds of files that a person adds, for test/core/kinds.sh:

    kinds.py DIR US5MD1MC.000 FOLDER_WITH_CELLS

DIR/cell/US5MD1MC.000 is the cell. DIR/updated has the same cell and an update,
which deletes its first buoy. DIR/set.zip is an exchange set. DIR/s101 has a small chart of S-101 and an update,
which adds an obstruction: both are made up here, as the test charts of tile57 are.
It prints the place of that buoy, as LON LAT."""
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


# ---- S-101: a square of water from 20 to 30 m, and in its update an obstruction
WEST, EAST, SOUTH, NORTH = -76.5, -76.4, 38.9, 39.0


def record(kind, *parts):
    """A record of ISO 8211 with these (TAG, DATA)"""
    table, body = b"", b""
    for tag, d in parts:
        d += b"\x1e"
        table += tag.encode() + b"%03d%04d" % (len(d), len(body))
        body += d
    base = 24 + len(table) + 1
    return b"%05d3%c 1 09%05d   3404" % (base + len(body), kind, base) + table + b"\x1e" + body


def at(*lat_lon):
    return b"".join(struct.pack("<i", round(v * 1e7)) for v in lat_lon)


def names(*words):
    return b"".join(w.encode() + b"\x1f" + struct.pack("<H", i) for i, w in enumerate(words, 1))


def dsid(update, counts):
    text = "S-100 Part 10a\x1f5.2\x1fINT.IHO.S-101.2.1\x1f2.1\x1f%d\x1f101TESTAA.%03d\x1f\x1f%sEN\x1f\x1f2.0\x1f" % (
        2 if update else 1, update, "20261222" if update else "20261221")
    size = struct.pack("<3d3I7I", 0, 0, 0, 10**7, 10**7, 100 if update else 10, *counts)
    return record(ord("D"), ("DSID", bytes([10, 1, 0, 0, 0]) + text.encode()), ("DSSI", size),
        ("ATCS", names("optimumDisplayScale", "depthRangeMinimumValue", "depthRangeMaximumValue", "valueOfSounding", "waterLevelEffect", "fileReference")),
        ("FTCS", names("DataCoverage", "DepthArea", "Obstruction")), ("ITCS", names("NauticalInformation")))


def feature(number, kind, spatial, place, **values):
    attrs = b"".join(struct.pack("<HHHB", int(k[1:]), 1, 0, 1) + v.encode() + b"\x1f" for k, v in values.items())
    return record(ord("D"), ("FRID", struct.pack("<BIHHB", 100, number, kind, 1, 1)), ("FOID", struct.pack("<HIH", 550, number, 1)),
        ("ATTR", attrs), ("SPAS", struct.pack("<BIBIIB", spatial, place, 1, 0, 0, 1)))


start = record(ord("L"), ("FTCS", b"0000;&   "))
chart = start + dsid(0, (0, 1, 0, 1, 0, 1, 2)) + b"".join((
    record(ord("D"), ("PRID", bytes([110, 1, 0, 0, 0, 1, 0, 1])), ("C2IT", at(SOUTH, WEST))),
    record(ord("D"), ("CRID", bytes([120, 1, 0, 0, 0, 1, 0, 1])), ("PTAS", bytes([110, 1, 0, 0, 0, 1, 110, 1, 0, 0, 0, 2])),
        ("C2IL", at(SOUTH, EAST, NORTH, EAST, NORTH, WEST))),
    record(ord("D"), ("SRID", bytes([130, 1, 0, 0, 0, 1, 0, 1])), ("RIAS", bytes([120, 1, 0, 0, 0, 1, 1, 1]))),
    feature(1, 1, 130, 1, a1="12000"), feature(2, 2, 130, 1, a2="20", a3="30")))
update = start + dsid(1, (0,) * 7) + record(ord("D"), ("PRID", struct.pack("<BIHB", 110, 9001, 1, 1)), ("C2IT", at(38.95, -76.45))) + \
    feature(9001, 3, 110, 9001, a4="1", a5="3")
os.mkdir(f"{to}/s101")
open(f"{to}/s101/101TESTAA.000", "wb").write(chart)
open(f"{to}/s101/101TESTAA.001", "wb").write(update)
