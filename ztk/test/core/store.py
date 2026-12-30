"""Plays a store of copies of NOAA's charts for store.sh.

    store.py CELLS DIR

It writes DIR/NAME-EDITION.zip for two editions of each chart, serves DIR/www, and
writes its port to DIR/port and each request to DIR/log. store.tcl signs the lists. A file
in DIR changes what it does: `lies` sends each chart with one other byte, `long` sends
more than the chart, and `limit` refuses each chart as one that asks for too many."""
import http.server
import os
import sys
import zipfile

cells, here = sys.argv[1:]
for file in os.listdir(cells):
    name = file[:-4]
    with open(os.path.join(cells, file), "rb") as f:
        chart = f.read()
    was = name.encode() + b".000\x1f1\x1f0\x1f"
    assert chart.count(was) == 1
    for edition in (1, 2):
        with zipfile.ZipFile(os.path.join(here, f"{name}-{edition}.zip"), "w", zipfile.ZIP_DEFLATED) as z:
            z.writestr(f"ENC_ROOT/{name}/{name}.000", chart.replace(was, was.replace(b"\x1f1\x1f", b"\x1f%d\x1f" % edition)))


class Server(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        with open(os.path.join(here, "log"), "a") as f:
            f.write(self.path + "\n")
        on = {x for x in ("lies", "long", "limit") if self.path.startswith("/z/") and os.path.exists(os.path.join(here, x))}
        try:
            with open(os.path.join(here, "www", *self.path.split("/")), "rb") as f:
                status, body = 200, f.read()
        except OSError:
            status, body = 403, b""
        if "limit" in on:
            status, body = 403, b""
        elif "lies" in on:
            body = body[:90] + bytes([body[90] ^ 1]) + body[91:]
        elif "long" in on:
            body += b"x" * 100000
        self.send_response(status)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Server)
server.daemon_threads = True
with open(os.path.join(here, "port.new"), "w") as f:
    f.write(str(server.server_address[1]))
os.rename(os.path.join(here, "port.new"), os.path.join(here, "port"))
server.serve_forever()
