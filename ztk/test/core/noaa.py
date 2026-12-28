"""Plays the server of NOAA for noaa.sh: a list of four charts, and their zips.

    noaa.py CELLS DIR

It writes its port to DIR/port and each request to DIR/log. A file in DIR changes
what it does: `down` answers nothing, `slow` stops in the middle of US4TE3W0, `new`
lists a new edition of US4TE3W0, and `shoal` one of US3CU1EF, with other depths."""
import http.server
import io
import os
import sys
import time
import zipfile
import zlib

cells, here = sys.argv[1:]
# The name, the district, and the box: WEST SOUTH EAST NORTH. The two of scale 4
# overlap, so the waters 5 and 7 both need them.
LIST = [("US3CU1EF", 5, (-77, 35, -75, 36)), ("US4TE3W0", 7, (-78, 33, -76, 35.5)), ("US4TE9X9", 5, (-77, 35, -76, 36)), ("US5OR2XF", 13, (-124, 45, -123, 46))]
# A chart that is a copy of another one, with a name of its own
COPY = {"US4TE9X9": "US4TE3W0"}


def is_on(name):
    return os.path.exists(os.path.join(here, name))


def pack(name, was=(), now=()):
    source = COPY.get(name, name)
    with open(os.path.join(cells, source + ".000"), "rb") as f:
        chart = f.read().replace(source.encode(), name.encode())
    for a, b in zip(was, now):
        assert chart.count(a) == 1 and len(a) == len(b)
        chart = chart.replace(a, b)
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr(f"ENC_ROOT/{name}/{name}.000", chart)
    return out.getvalue()


ZIPS = {name: pack(name) for name, *_ in LIST}
SHOAL = pack("US3CU1EF", (b"914.4", b"1828.8"), (b"001.4", b"0003.8"))


def catalog():
    out = "<ENC_Product_Catalog><date_valid>20260301</date_valid>"
    for name, district, (w, s, e, n) in LIST:
        edition = 999 if name == "US4TE3W0" and is_on("new") or name == "US3CU1EF" and is_on("shoal") else 1
        out += (f"<cell><name>{name}</name><lname>{name}</lname><cscale>80000</cscale><edtn>{edition}</edtn><updn>0</updn><isdt>20260301</isdt>"
                f"<zipfile_location>https://www.charts.noaa.gov/ENCs/{name}.zip</zipfile_location><zipfile_size>{len(ZIPS[name])}</zipfile_size>"
                f"<coast_guard_district>{district}</coast_guard_district><panel><vertex><lat>{s}</lat><long>{w}</long></vertex>"
                f"<vertex><lat>{n}</lat><long>{e}</long></vertex></panel></cell>")
    return (out + "</ENC_Product_Catalog>").encode()


class Server(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def send(self, status, body=b"", length=None, **headers):
        self.send_response(status)
        self.send_header("Content-Length", str(len(body) if length is None else length))
        for k, v in headers.items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        with open(os.path.join(here, "log"), "a") as f:
            f.write(self.path + "\n")
        name = os.path.basename(self.path)
        if self.path == "/large":
            self.send(200, bytes(range(256)) * 12000)
        elif self.path in ("/moved", "/round"):
            self.send(302, Location="/large" if self.path == "/moved" else "/round")
        elif self.path == "/other":
            self.send(302, Location="ftp://127.0.0.1/large")
        elif self.path == "/short":
            self.send(200, b"hello", 500)
        elif self.path == "/quiet":
            self.send(200, b"hello", 500)
            self.wfile.flush()
            time.sleep(3)
        elif is_on("down"):
            return
        elif name == "ENCProdCat.xml":
            # The list has a mark, and who has it gets no body.
            body = catalog()
            mark = f'"{zlib.crc32(body):x}:list"'
            if self.headers.get("If-None-Match") == mark:
                with open(os.path.join(here, "log"), "a") as f:
                    f.write("unchanged\n")
                self.send(304, length=len(body), ETag=mark)
            else:
                self.send(200, body, ETag=mark)
        elif name[:-4] in ZIPS:
            body = SHOAL if name == "US3CU1EF.zip" and is_on("shoal") else ZIPS[name[:-4]]
            if name == "US4TE3W0.zip" and is_on("slow"):
                self.send(200, body[: len(body) // 2], len(body))
                self.wfile.flush()
                while is_on("slow"):
                    time.sleep(0.05)
                return
            self.send(200, body)
        else:
            self.send(404)


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Server)
server.daemon_threads = True
with open(os.path.join(here, "port.new"), "w") as f:
    f.write(str(server.server_address[1]))
os.rename(os.path.join(here, "port.new"), os.path.join(here, "port"))
server.serve_forever()
