#!/bin/sh
# The first run on a Raspberry Pi: what the machine is, and the speed of the
# chart in each of the three ways to draw it. The screen of the Pi must be on.
#
#   sh bench.sh [CHART.pmtiles]      the report goes to report.txt too
#
# It says no name of the machine and no address.
cd "$(dirname "$0")" || exit 1
chart=${1:-chart.pmtiles}
export LOOKOUT_PROGRAM=lookout-chart
export LOOKOUT_VIEW="${LOOKOUT_VIEW:--76.4767,38.9763,14}"
{
  echo "== machine"
  tr -d '\0' < /proc/device-tree/model 2> /dev/null; echo
  grep PRETTY_NAME /etc/os-release
  uname -mr
  ldd --version 2> /dev/null | head -n 1
  echo "renderer of ztk: ${ZTK_RENDERER:-the choice of start.sh}"
  echo "session ${XDG_SESSION_TYPE:-unknown}, wayland '${WAYLAND_DISPLAY:-}', x11 '${DISPLAY:-}'"
  grep MemTotal /proc/meminfo
  ls /usr/share/vulkan/icd.d
  command -v vulkaninfo > /dev/null && vulkaninfo --summary 2> /dev/null | grep -E 'deviceName|driverInfo|apiVersion'
  echo "== shared texture against copy"
  timeout 120 sh start.sh "$chart" check
  for size in 1000x700 1900x1000 720x1280; do
    export LOOKOUT_SIZE=$size
    echo "== $size, shared texture"
    ZTK_RENDER_DEBUG=1 timeout 180 sh start.sh "$chart" bench 200
    echo "== $size, copy"
    LOOKOUT_COPY=1 timeout 180 sh start.sh "$chart" bench 200
    echo "== $size, canvas"
    timeout 180 sh start.sh "$chart" -renderer canvas bench 50
  done
} 2>&1 | tee report.txt
