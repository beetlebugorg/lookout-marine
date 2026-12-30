"""Runs a test with no way to the internet, only to its own computer.

    python3 test/offline.py PROGRAM ?ARG ...?

No test and no agent asks a server of somebody else, not one time. So a test that tries
to go out reaches nobody, and it fails even when all else in it is green:

    offline: this went out, and no test may: charts.noaa.gov (a name), 192.0.2.1 port 80

It ends with the code of PROGRAM, or with 1 when something went out. When it cannot close
the way out, it runs nothing and ends with 2.

Linux: PROGRAM gets a network of its own, which is only the loopback. Each address of the
world leads back to this computer, where nobody answers, and a listener writes down who
was asked. It needs no root, but the right to make a user namespace. Ubuntu may refuse
that: sudo sysctl kernel.apparmor_restrict_unprivileged_userns=0
Mac: sandbox-exec refuses each connection to another computer. It does not name the
address, so there only the test itself can fail. It also gives no sound to a test: the
collision alarm is loud, and a shared screen carries it to another person even when the
Mac is muted. One sandbox cannot start inside another, so this one does both."""
import ctypes
import fcntl
import os
import platform
import signal
import socket
import struct
import subprocess
import sys
import threading

NEWUSER, NEWNET = 0x10000000, 0x40000000
MAC = """(version 1)(allow default)
(deny network-outbound (remote ip "*:*"))
(allow network-outbound (remote ip "localhost:*"))
(deny mach-lookup (global-name-regex #"^com\\.apple\\.audio"))
(deny iokit-open (iokit-user-client-class "IOAudioEngineUserClient"))"""


def stop(why):
    print(f"offline: nothing ran, as the way to the internet is not closed: {why}", file=sys.stderr)
    sys.exit(2)


def clean():
    """The environment with no proxy: a test must ask the address itself, so we see it."""
    return {k: v for k, v in os.environ.items() if not k.lower().endswith("_proxy")}


def close_network():
    """A network of our own: the loopback is up, and each address leads to it."""
    uid, gid = os.getuid(), os.getgid()
    if ctypes.CDLL(None, use_errno=True).unshare(NEWUSER | NEWNET):
        raise OSError(ctypes.get_errno(), "unshare: " + os.strerror(ctypes.get_errno()))
    for name, text in ("setgroups", "deny"), ("uid_map", f"{uid} {uid} 1"), ("gid_map", f"{gid} {gid} 1"):
        with open("/proc/self/" + name, "w") as f:
            f.write(text)
    lo = socket.if_nametoindex("lo")
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        ask = struct.pack("16sh14x", b"lo", 0)
        flags = struct.unpack("16sh14x", fcntl.ioctl(s, 0x8913, ask))[1]  # SIOCGIFFLAGS
        fcntl.ioctl(s, 0x8914, struct.pack("16sh14x", b"lo", flags | 1))  # SIOCSIFFLAGS, IFF_UP
    route(socket.AF_INET, lo)
    try:
        route(socket.AF_INET6, lo)
    except OSError:
        pass  # A computer with no IPv6 has no way out over it either


def route(family, lo):
    """ip route add local default dev lo"""
    # rtmsg: table local (255), protocol boot (3), scope host (254), type local (2)
    body = struct.pack("BBBBBBBBI", family, 0, 0, 0, 255, 3, 254, 2, 0) + struct.pack("HHI", 8, 4, lo)
    # RTM_NEWROUTE (24), with NLM_F_REQUEST, ACK, EXCL, and CREATE
    head = struct.pack("IHHII", 16 + len(body), 24, 0x605, 1, 0)
    with socket.socket(socket.AF_NETLINK, socket.SOCK_RAW, 0) as s:
        s.bind((0, 0))
        s.send(head + body)
        error = struct.unpack_from("i", s.recv(4096), 16)[0]
    if error:
        raise OSError(-error, "route: " + os.strerror(-error))


def question(data):
    """The name that a DNS packet asks for, or None."""
    words, at = [], 12
    while at < len(data) and data[at]:
        words.append(data[at + 1:at + 1 + data[at]].decode("ascii", "replace"))
        at += 1 + data[at]
    return ".".join(words) or None


def asked(packet):
    """Whom an IP packet asks, as a person reads it. None: it stays on this computer."""
    if len(packet) < 28:
        return None
    if packet[0] >> 4 == 4:
        kind, at, family, to = packet[9], (packet[0] & 15) * 4, socket.AF_INET, packet[16:20]
        here = to[0] == 127 or to[0] >= 224 or to[0] == 0  # Loopback, the group calls, and 0.0.0.0
    elif packet[0] >> 4 == 6 and len(packet) >= 48:
        kind, at, family, to = packet[6], 40, socket.AF_INET6, packet[24:40]
        here = to == bytes(15) + b"\1" or to[0] == 255 or to[:2] == b"\xfe\x80"
    else:
        return None
    if len(packet) < at + 8:
        return None
    port = struct.unpack_from("!H", packet, at + 2)[0]
    if kind == socket.IPPROTO_UDP and port == 53:
        name = question(packet[at + 8:])
        # The name of a local thing needs no server
        return f"{name} (a name)" if name and name != "localhost" else None
    first = kind == socket.IPPROTO_TCP and len(packet) > at + 13 and packet[at + 13] & 0x12 == 2
    if here or not (first or kind == socket.IPPROTO_UDP):
        return None
    return f"{socket.inet_ntop(family, to)} port {port}"


def linux(command):
    try:
        close_network()
        ear = socket.socket(socket.AF_PACKET, socket.SOCK_DGRAM, socket.htons(3))
        ear.bind(("lo", 3))
        ear.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 1 << 24)
    except OSError as e:
        stop(e)
    out = {}
    over = threading.Event()
    ear.settimeout(0.2)

    def listen():
        while True:
            try:
                who = asked(ear.recv(2048))
            except TimeoutError:
                if over.is_set():
                    return
                continue
            if who:
                out[who] = 1

    thread = threading.Thread(target=listen, daemon=True)
    thread.start()
    code = run(command)
    over.set()
    thread.join(10)
    if out:
        print("offline: this went out, and no test may: " + ", ".join(out), file=sys.stderr)
        return 1
    return code


def run(command):
    try:
        child = subprocess.Popen(command, env=clean())
    except OSError as e:
        print(f"offline: {e}", file=sys.stderr)
        return 127
    for name in signal.SIGTERM, signal.SIGHUP:
        signal.signal(name, lambda number, _: child.send_signal(number))
    signal.signal(signal.SIGINT, signal.SIG_IGN)  # The terminal gives it to the child too
    code = child.wait()
    return 128 - code if code < 0 else code


def main():
    command = sys.argv[1:]
    if not command:
        print(__doc__)
        return 2
    if platform.system() == "Linux":
        return linux(command)
    if platform.system() == "Darwin":
        return run(["/usr/bin/sandbox-exec", "-p", MAC] + command)
    stop("this works only on Linux and on a Mac")


if __name__ == "__main__":
    sys.exit(main())
