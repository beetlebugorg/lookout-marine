#!/bin/sh
# Starts Lookout Marine on a Raspberry Pi.
#
#   sh start.sh [CHART.pmtiles ...]
#
# bench.sh starts the small program lookout-chart with it (LOOKOUT_PROGRAM).
cd "$(dirname "$0")" || exit 1
exec "./${LOOKOUT_PROGRAM:-lookout}" "${@:-chart.pmtiles}"
