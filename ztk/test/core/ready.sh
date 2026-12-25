#!/bin/sh
# Runs test/core/ready.tcl two times with one new folder for the home of the
# person: the second start must find the charts of the first.
# It needs a screen, as the app waits 2 seconds for a new chart to be in view,
# and with ZTK_HEADLESS=1 the clock jumps over that. With no
# -noreset the X server starts over between the two starts:
#     xvfb-run -s "-screen 0 1400x1000x24 -noreset" test/core/ready.sh zig-out/bin/lookout
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$here/../../..
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir "$t/in" "$t/in/empty" "$t/home"
cp "$(find "$root/zig-pkg" -name US5MD1MC.000 | head -1)" "$t/in/"
python3 - "$t/in" "$root/test/cells" <<'P'
import sys, zipfile
to, cells = sys.argv[1:]
names = ["US3CU1EF", "US4TE3W0", "US5OR2XF"]
for name in ("three.zip", "stop.zip"):
    with zipfile.ZipFile(f"{to}/{name}", "w", zipfile.ZIP_DEFLATED) as z:
        for n in names:
            z.write(f"{cells}/{n}.000", f"ENC_ROOT/{n}/{n}.000")
        # A name that leads out of the folder of the app.
        z.write(f"{cells}/US5OR2XF.000", "../../../../US5XX1XX.000")
open(f"{to}/text.000", "w").write("This is no chart.")
P
for step in make again; do
  HOME=$t/home XDG_CONFIG_HOME=$t/home/config XDG_DATA_HOME=$t/home/data "$1" "$here/ready.tcl" "$t/in" $step "${2:-}"
done
