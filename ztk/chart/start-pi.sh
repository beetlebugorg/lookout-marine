#!/bin/sh
# Starts Lookout Marine on a Raspberry Pi.
#
#   sh start.sh [CHART.pmtiles ...]
#
# bench.sh starts the small program lookout-chart with it (LOOKOUT_PROGRAM).
#
# On Wayland, ztk loses the picture of the chart when it draws the window with
# the graphics chip of the Pi (driver v3d). It draws the window on the CPU
# there, and the core still draws the chart on the chip. X11 needs no setting.
# ZTK_RENDERER=vulkan asks for the chip all the same.
cd "$(dirname "$0")" || exit 1
if [ -n "${WAYLAND_DISPLAY:-}" ] && [ -z "${ZTK_RENDERER:-}" ]; then
  for d in /sys/class/drm/renderD*/device/driver; do
    case $(readlink "$d") in */v3d) export ZTK_RENDERER=cpu;; esac
  done
fi
exec "./${LOOKOUT_PROGRAM:-lookout}" "${@:-chart.pmtiles}"
