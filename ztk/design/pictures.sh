#!/bin/sh
# Draws the pictures of the design. Needs ztk and tile57 in PATH, or their
# names in ZTK and TILE57, and the chart cell US5MD1MC.000 as the first
# argument (tile57 has it in bindings/go/testdata). The boat, the vessels, and
# all numbers are made up.
#
#   ./pictures.sh US5MD1MC.000 FOLDER      writes PNG files into FOLDER
set -eu
[ $# -eq 2 ] || { sed -n '2,7p' "$0" >&2; exit 2; }
here=$(cd "$(dirname "$0")" && pwd); out=$2
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/c" "$out"
python3 "$here/views.py" > "$tmp/views"
python3 "$here/coast.py" "$here/../../vendor/gshhg/coastline.geojson.gz" > "$tmp/coast"
while read -r dev view size; do
  for pal in day night; do
    "${TILE57:-tile57}" png "$1" --view "$view" --size "$size" -o "$tmp/c/$dev-$pal.png" --palette $pal \
      --scale 2 --no-other --no-names --soundings --safety 2 --shallow 2 --deep 5 > /dev/null 2>&1
  done
done < "$tmp/views"
n=0 pids=
done_() { for p in $pids; do wait "$p"; done; n=0 pids=; }
one() {
  case $2 in tablet) size=1180x820;; computer) size=1440x868;; *) size=390x844;; esac
  HERE=$tmp CSCL=12000 DEVICE=$2 PALETTE=$3 ALARM=$4 OLD=$5 PANEL=${6:-} OUT=$out/$1.png \
    "${ZTK:-ztk}" --headless --scale 2 --size $size --allow file,channels,clock,event,env "$here/chart.tcl" &
  pids="$pids $!"; n=$((n + 1)); [ $n -lt 4 ] || done_
}
for pal in day night; do
  for dev in phone tablet computer; do
    one $dev-$pal $dev $pal 0 0
    one $dev-$pal-alarm-old-depth $dev $pal 1 1
  done
  for dev in phone tablet computer; do
    for panel in depths charts object; do one $dev-$pal-$panel $dev $pal 0 0 $panel; done
    one $dev-$pal-vessel $dev $pal 1 0 vessel
  done
  for panel in display text vesselpage alarms connections plugins advanced vessels welcome source waters terms setup ready consent search marker; do one phone-$pal-$panel phone $pal 0 0 $panel; done
  one phone-$pal-settings phone $pal 0 0 settings
  one phone-$pal-moved moved $pal 0 0
  one phone-$pal-no-depth phone $pal 0 2
done
for dev in tablet computer; do for panel in vessels alarms setup waters search marker; do one $dev-day-$panel $dev day 0 0 $panel; done; done
done_
