#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Films the demo of the website, ztk/demo/film.demo, with the real app:
#
#   sh scripts/film.sh CHARTS FOLDER [DEMO [SECONDS]]
#
# CHARTS is a folder of cells, such as ENC_ROOT of the NOAA file for California.
# SIZE is the window, 1280x800 or such as 390x844, and FORM is mouse or finger:
#
#   SIZE=390x844 FORM=finger sh scripts/film.sh CHARTS FOLDER demo/film-phone.demo 20
#
# FOLDER gets film.mp4 and film.webp, its first picture, for docs/docs/img, and
# keeps the prepared charts for the next time. The app runs on an X screen that
# nobody sees, with settings of its own and no sound. It needs Linux, Xvfb,
# ffmpeg, and zig-out/bin/lookout of ztk/.
set -eu
[ $# -ge 2 ] || { sed -n '4,17p' "$0" >&2; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd); charts=$(cd "$1" && pwd)
mkdir -p "$2/home/run"; out=$(cd "$2" && pwd); demo=${3:-demo/film.demo}; seconds=${4:-60}
chmod 700 "$out/home/run"; screen=:${SCREEN:-97}; app=; x=; window=${SIZE:-1280x800}
trap 'kill $app $x 2>/dev/null || :' EXIT
Xvfb "$screen" -screen 0 "${window}x24" -nocursor > "$out/x.log" 2>&1 & x=$!
sleep 2
unset WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS ZTK_HEADLESS 2>/dev/null || :
printf 'pcm.!default { type null }\nctl.!default { type null }\n' > "$out/home/silent.conf"
export DISPLAY="$screen" HOME="$out/home" XDG_RUNTIME_DIR="$out/home/run" ALSA_CONFIG_PATH="$out/home/silent.conf"
export PULSE_SERVER=unix:/nowhere PIPEWIRE_REMOTE=nowhere LOOKOUT_MULTI=1
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME XDG_STATE_HOME 2>/dev/null || :
cd "$here/ztk"
if [ ! -e "$out/ready" ]; then
  # The first start prepares the charts. They are ready when the app has joined
  # them and wrote nothing more for 40 seconds. After LIMIT seconds it is a fault.
  zig-out/bin/lookout app/main.tcl "$charts" > "$out/prepare.log" 2>&1 & app=$!
  size=-1; still=0; all=0
  while [ $still -lt 40 ]; do
    sleep 5; all=$((all + 5)); now=$(wc -c < "$out/prepare.log")
    if [ "$now" = "$size" ] && grep -q '^composed' "$out/prepare.log"; then still=$((still + 5)); else still=0; fi
    size=$now
    [ $all -lt "${LIMIT:-1800}" ] || { echo "film.sh: the charts are not ready, see $out/prepare.log" >&2; exit 1; }
  done
  kill $app; wait $app 2>/dev/null || :; touch "$out/ready"
fi
zig-out/bin/lookout demo/play.tcl "$demo" "-${FORM:-mouse}" -size "$window" > "$out/app.log" 2>&1 & app=$!
ffmpeg -y -loglevel error -f x11grab -draw_mouse 0 -framerate 30 -video_size "$window" -i "$screen" -t "$seconds" \
  -c:v libx264 -preset ultrafast -crf 6 "$out/take.mkv"
kill $app; wait $app 2>/dev/null || :
# START and LENGTH cut the take, in seconds. Look at take.mkv first: the film begins
# when the chart is whole, and ends before the day comes back. On the website it is
# START=5.5 LENGTH=35.7.
ffmpeg -y -loglevel error -ss "${START:-0}" -t "${LENGTH:-40}" -i "$out/take.mkv" -an \
  -c:v libx264 -preset veryslow -crf 26 -pix_fmt yuv420p -movflags +faststart "$out/film.mp4"
ffmpeg -y -loglevel error -i "$out/film.mp4" -frames:v 1 -quality 82 "$out/film.webp"
ls -l "$out/film.mp4" "$out/film.webp"
