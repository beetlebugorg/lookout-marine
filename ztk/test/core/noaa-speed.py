"""Gives the app the true files of NOAA for noaa-speed.sh, and keeps each one.

    noaa-speed.py KEEP DIR

A file that KEEP does not have comes from charts.noaa.gov with curl. The next
run has it from KEEP, so the network is not in the numbers. The port is in
DIR/port, and DIR/log has a line for each file."""
import http.server
import os
import subprocess
import sys

keep, here = sys.argv[1:]


class Server(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        name = os.path.basename(self.path)
        at = os.path.join(keep, name)
        if not os.path.exists(at):
            new = f"{at}.{id(self)}.new"
            if subprocess.run(["curl", "-sSfL", "-o", new, "https://charts.noaa.gov/ENCs/" + name]).returncode == 0:
                os.replace(new, at)
        body = open(at, "rb").read() if os.path.exists(at) else b""
        with open(os.path.join(here, "log"), "a") as f:
            f.write(f"{name} {len(body)}\n")
        self.send_response(200 if body else 404)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Server)
with open(os.path.join(here, "new"), "w") as f:
    f.write(str(server.server_port))
os.rename(os.path.join(here, "new"), os.path.join(here, "port"))
server.serve_forever()
