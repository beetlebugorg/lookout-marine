#!/usr/bin/env python3
"""Runs a program on a virtual screen with two pixels for each point, as a Mac, a
phone, and the Raspberry Pi have it:

    test/core/sharp.py zig-out/bin/lookout test/core/sharp.tcl

Each test with the real core can run so. It needs Xvfb and libX11. SCALE=1.5 gives
another density. It fails when the program opened no window: then the app had one
pixel for each point, and the run says nothing about a sharp screen.
"""
import ctypes, os, subprocess, sys

def main():
    r, w = os.pipe()
    server = subprocess.Popen(["Xvfb", "-displayfd", str(w), "-screen", "0", "2800x2000x24", "-nolisten", "tcp", "-noreset"],
                              pass_fds=(w,), stderr=subprocess.DEVNULL)
    os.close(w)
    try:
        return run(":" + os.read(r, 20).decode().strip())
    finally:
        server.terminate()

def run(display):
    x = ctypes.CDLL("libX11.so.6")
    pointer, number, whole = ctypes.c_void_p, ctypes.c_ulong, ctypes.c_int
    x.XOpenDisplay.restype = pointer
    x.XDefaultRootWindow.argtypes, x.XDefaultRootWindow.restype = [pointer], number
    x.XInternAtom.argtypes, x.XInternAtom.restype = [pointer, ctypes.c_char_p, whole], number
    x.XChangeProperty.argtypes = [pointer, number, number, number, whole, whole, ctypes.c_char_p, whole]
    x.XSelectInput.argtypes = [pointer, number, ctypes.c_long]
    x.XPending.argtypes = [pointer]
    x.XNextEvent.argtypes = [pointer, pointer]
    x.XSync.argtypes = [pointer, whole]
    d = x.XOpenDisplay(display.encode())
    root = x.XDefaultRootWindow(d)
    text = b"Xft.dpi:\t%d\n" % round(96 * float(os.environ.get("SCALE", "2")))
    text += b"\n" * (-len(text) % 4)  # The ztk of today stops at another length.
    x.XChangeProperty(d, root, x.XInternAtom(d, b"RESOURCE_MANAGER", 0), 31, 8, 0, text, len(text))
    x.XSelectInput(d, root, 1 << 19)  # SubstructureNotify: a window opens.
    x.XSync(d, 0)
    # An empty ZTK_HEADLESS wins over the 1 in the scripts of this folder.
    env = dict(os.environ, DISPLAY=display, ZTK_HEADLESS="")
    env.pop("WAYLAND_DISPLAY", None)
    code = subprocess.run(sys.argv[1:], env=env).returncode
    x.XSync(d, 0)
    event = (ctypes.c_long * 24)()
    windows = 0
    while x.XPending(d):
        x.XNextEvent(d, event)
        windows += ctypes.c_int.from_address(ctypes.addressof(event)).value == 19  # MapNotify
    if not windows:
        print("FAILED: no window opened, so the screen was not sharp")
        return 1
    return code

sys.exit(main())
