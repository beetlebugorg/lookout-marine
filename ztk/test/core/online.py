"""Plays a map service for online.sh.

    online.py DIR

It writes its port to DIR/port and each request to DIR/log. /style.json is a map
style with PNG tiles, /red.json another one with the same names in it, and
/n0.json and so on have a name of their own. The tiles
of /broken.json do not come, and /gap.json has one hole in each 16 tiles. /spy.json is one that names files of this device.
/satellite/tiles.json is a TileJSON, and /satellite/moved.json an address that
moved to it. They have a folder of their own, because the core takes a style.json
beside a TileJSON. With the file DIR/slow, a tile takes 5 seconds."""
import http.server
import json
import os
import struct
import sys
import time
import zlib

here = sys.argv[1]
CREDIT = "<a href='https://example.org'>&copy; The mappers</a>"


def png(z, x, y, red):
    """Squares of two colors, so that a person sees each tile."""
    dark = (x + y) % 2
    line = bytes((220 if red else 40, 120 + 60 * dark, 200 - 80 * dark)) * 256
    raw = b"".join(b"\0" + line for _ in range(256))

    def part(name, data):
        return struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))

    return b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", 256, 256, 8, 2, 0, 0, 0)) + part(b"IDAT", zlib.compress(raw)) + part(b"IEND", b"")


class Service(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def answer(self, status, body, kind="application/json", **more):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        for name, value in more.items():
            self.send_header(name, value)
        self.end_headers()
        self.wfile.write(body)

    def gap(self):
        """One tile of each 16 does not come."""
        z, x, y = self.path[5:-4].split("/")
        return int(x) % 4 == 0 and int(y) % 4 == 0

    def do_GET(self):
        with open(os.path.join(here, "log"), "a") as f:
            f.write(f"{self.client_address[1]} {self.path}\n")
        base = f"http://127.0.0.1:{self.server.server_port}"
        source = {"type": "raster", "tiles": [base + "/t/{z}/{x}/{y}.png"], "tileSize": 256, "minzoom": 0, "maxzoom": 16, "attribution": CREDIT}
        if self.path == "/style.json":
            style = {"version": 8, "name": "Harbor map", "sources": {"a": source}, "layers": [{"id": "a", "type": "raster", "source": "a"}]}
            self.answer(200, json.dumps(style).encode())
        elif self.path == "/red.json":
            source["tiles"] = [base + "/red/{z}/{x}/{y}.png"]
            style = {"version": 8, "name": "Red map", "sources": {"a": source}, "layers": [{"id": "a", "type": "raster", "source": "a"}]}
            self.answer(200, json.dumps(style).encode())
        elif self.path == "/broken.json":
            source["tiles"] = [base + "/broken/{z}/{x}/{y}.png"]
            style = {"version": 8, "name": "Broken", "sources": {"a": source}, "layers": [{"id": "a", "type": "raster", "source": "a"}]}
            self.answer(200, json.dumps(style).encode())
        elif self.path == "/gap.json":
            source["tiles"] = [base + "/gap/{z}/{x}/{y}.png"]
            style = {"version": 8, "name": "Gap", "sources": {"a": source}, "layers": [{"id": "a", "type": "raster", "source": "a"}]}
            self.answer(200, json.dumps(style).encode())
        elif self.path.startswith("/gap/") and self.gap():
            self.answer(503, b"")
        elif self.path.startswith("/broken/"):
            self.answer(503, b"")
        elif self.path.startswith("/n"):
            name = self.path[1:-5]
            style = {"version": 8, "name": name, "sources": {name: source}, "layers": [{"id": "a", "type": "raster", "source": name}]}
            self.answer(200, json.dumps(style).encode())
        elif self.path == "/spy.json":
            source["tiles"] = ["file://" + here + "/secret/{z}/{x}/{y}.png"]
            style = {"version": 8, "name": "Spy", "sources": {"a": source}, "layers": [{"id": "a", "type": "raster", "source": "a"}]}
            self.answer(200, json.dumps(style).encode())
        elif self.path == "/satellite/tiles.json":
            self.answer(200, json.dumps({"tilejson": "2.2.0", "name": "Satellite", **{k: v for k, v in source.items() if k not in ("type", "tileSize")}}).encode())
        elif self.path == "/satellite/moved.json":
            self.answer(302, b"", Location="/satellite/tiles.json")
        elif self.path.startswith(("/t/", "/red/", "/gap/")):
            if os.path.exists(os.path.join(here, "slow")):
                time.sleep(5)
            kind, z, x, y = self.path[1:-4].split("/")
            self.answer(200, png(int(z), int(x), int(y), kind == "red"), "image/png")
        else:
            self.answer(404, b"")



class Server(http.server.ThreadingHTTPServer):
    # The queue of Python holds 5 new connections. With more, the kernel drops
    # one, and the app waits 1, 3, or 7 seconds before it tries again.
    request_queue_size = 128


server = Server(("127.0.0.1", 0), Service)
server.daemon_threads = True
with open(os.path.join(here, "port.new"), "w") as f:
    f.write(str(server.server_port))
os.rename(os.path.join(here, "port.new"), os.path.join(here, "port"))
server.serve_forever()
