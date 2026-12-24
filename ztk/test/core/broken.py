"""Files that are no charts and damaged ones, for test/core/broken.sh:

    broken.py DIR CELL.000 CHART.pmtiles"""
import os, sqlite3, sys, zipfile

to, cell, ready = sys.argv[1:]
data, tiles = open(cell, "rb").read(), open(ready, "rb").read()


def put(name, body):
    os.makedirs(os.path.dirname(f"{to}/{name}"), exist_ok=True)
    open(f"{to}/{name}", "wb").write(body)


put("good/US3CU1EF.000", data)
put("bad/text.000", b"This is a letter, and no chart.\n")
put("bad/empty.000", b"")
put("bad/half.000", data[: len(data) // 3])
put("bad/noise.000", bytes(i * 73 % 251 for i in range(60000)))
put("bad/letter.pdf", b"%PDF-1.4\nnothing\n%%EOF\n")
put("bad/photo.jpg", b"\xff\xd8\xff\xe0" + bytes(5000))
put("bad/empty.pmtiles", b"")
put("bad/text.pmtiles", b"This is a letter, and no chart.\n" * 9)
put("bad/half.pmtiles", tiles[: len(tiles) // 3])
put("bad/head.pmtiles", tiles[:60])
put("bad/text.kap", b"This is a letter, and no chart.\n")
put("bad/text.mbtiles", b"This is a letter, and no chart.\n" * 40)
put("bad/text.zip", b"This is a letter, and no chart.\n")
put("bad/My letter \u00e4 [1].000", b"no chart")
put("folder/letter.txt", b"no chart")
os.makedirs(f"{to}/nothing")
with zipfile.ZipFile(f"{to}/bad/letters.zip", "w") as z:
    z.writestr("letter.txt", "no chart")
with zipfile.ZipFile(f"{to}/whole.zip", "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("ENC_ROOT/US3CU1EF.000", data)
whole = open(f"{to}/whole.zip", "rb").read()
os.remove(f"{to}/whole.zip")
put("bad/half.zip", whole[: len(whole) // 2])
with zipfile.ZipFile(f"{to}/bad/out.zip", "w") as z:  # a name that leaves the folder
    z.writestr("../../../US3CU1EF.000", data)
db = sqlite3.connect(f"{to}/bad/list.mbtiles")  # a database, and no picture
db.execute("create table a(b)")
db.commit()
db.close()
