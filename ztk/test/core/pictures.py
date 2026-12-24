"""Pictures of charts of one color for test/core/pictures.sh:

    pictures.py DIR

DIR/folder has three files: Bing (red) and Esri (green) over Annapolis, and
Google (red) over Baltimore. DIR/sheet.kap is a small chart sheet at sea."""
import math, os, sqlite3, struct, sys, zlib

to = sys.argv[1]


def png(color):
    def part(name, data):
        return struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))
    row = b"\0" + bytes(color) * 256
    return b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", 256, 256, 8, 2, 0, 0, 0)) + part(b"IDAT", zlib.compress(row * 256)) + part(b"IEND", b"")


def mbtiles(path, color, west, south, east, north):
    db = sqlite3.connect(path)
    db.execute("create table metadata (name text, value text)")
    db.execute("create table tiles (zoom_level integer, tile_column integer, tile_row integer, tile_data blob)")
    db.executemany("insert into metadata values (?, ?)", {
        "name": os.path.basename(path), "format": "png", "type": "baselayer", "minzoom": "8", "maxzoom": "14",
        "bounds": f"{west},{south},{east},{north}"}.items())
    tile = png(color)
    for z in range(8, 15):
        n = 2 ** z
        x = lambda lon: int((lon + 180) / 360 * n)
        y = lambda lat: int((1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * n)
        for i in range(x(west), x(east) + 1):
            for j in range(y(north), y(south) + 1):
                db.execute("insert into tiles values (?, ?, ?, ?)", (z, i, n - 1 - j, tile))
    db.commit()
    db.close()


os.mkdir(f"{to}/folder")
here = (-76.54, 38.93, -76.40, 39.02)
mbtiles(f"{to}/folder/Annapolis_Bing.mbtiles", (230, 20, 20), *here)
mbtiles(f"{to}/folder/Annapolis_Esri.mbtiles", (20, 200, 20), *here)
mbtiles(f"{to}/folder/Baltimore_Google.mbtiles", (230, 20, 20), -76.60, 39.24, -76.50, 39.30)

with open(f"{to}/sheet.kap", "wb") as f:
    f.write(b"""BSB/NA=TEST SHEET,NU=1,RA=64,64,DU=254
KNP/SC=50000,GD=WGS84,PR=MERCATOR
CED/SE=01,RE=02,ED=07/04/1999
DTM/0,0
IFM/4
RGB/1,255,0,0
RGB/2,0,0,255
REF/1,0,0,41.1000000,-70.0000000
REF/2,63,0,41.1000000,-69.9000000
REF/3,0,63,41.0000000,-70.0000000
REF/4,63,63,41.0000000,-69.9000000
PLY/1,41.1000000,-70.0000000
PLY/2,41.1000000,-69.9000000
PLY/3,41.0000000,-69.9000000
PLY/4,41.0000000,-70.0000000
\x1a\0\x04""")
    # Runs of eight points: (color << 3) | 7
    for y in range(64):
        f.write(bytes([y] + [((1 if (x < 32) == (y < 32) else 2) << 3) | 7 for x in range(0, 64, 8)] + [0]))
