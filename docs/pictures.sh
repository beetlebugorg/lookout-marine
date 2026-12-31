#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: MIT
#
# The pictures of the guide lie outside of git: in the pre-release `pictures`
# of this repository, one file for each set. docs/pictures.tsv names the set
# that the guide uses, and the sha256 of each picture in it. So a new set is
# one small commit that a person reads, and no picture changes unseen.
#
#   sh docs/pictures.sh fetch          puts the set of the list into docs/docs/img.
#                                      The website and a build at home run it
#                                      before flight-manual
#   sh docs/pictures.sh cells DIR ?STATE?
#                                      puts the charts of the list into DIR, for
#                                      ztk/design/guide.sh (CELLS=DIR/ENC_ROOT)
#   sh docs/pictures.sh noaa DIR ?STATE?
#                                      fetches the charts of a state from NOAA
#                                      into DIR/cells-STATE-DATE.zip, for a new
#                                      fixed set. STATE is maryland (the guide)
#                                      or california (San Francisco); maryland
#                                      when it is left out
#   sh docs/pictures.sh pack IN OUT ID makes OUT/pictures-ID.tar and OUT/pictures.tsv
#                                      out of the pictures in IN. A PNG becomes
#                                      NAME.webp for the site and NAME.jpg for the
#                                      book, each at most 200 KB; a WebP or JPEG
#                                      goes in as it is. An SVG with a PNG inside
#                                      gets a JPEG inside: the book reads no WebP,
#                                      and so one file serves both. CELLS=FILE
#                                      names the charts in the new list, in place
#                                      of the ones of the same state
#
# A file whose sha256 differs from the list stops the script, and it changes
# no file in docs/docs/img then. A fetched set stays in the cache, at
# ${XDG_CACHE_HOME:-$HOME/.cache}/lookout-pictures.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
list=${PICTURES_LIST:-$here/pictures.tsv}
img=${PICTURES_IMG:-$here/docs/img}
base=${PICTURES_BASE:-https://github.com/beetlebugorg/lookout-marine/releases/download/pictures}
most=204800
say() { echo "pictures: $*"; }
die() { echo "pictures: $*" >&2; exit 1; }

sum() { if command -v sha256sum > /dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }
# The name and the sha256 of the line KIND of the list
entry() { awk -F'\t' -v k="$1" '$1 == k {print $2 "\t" $3; n++} END {exit n != 1}' "$list" || die "$list needs one line $1"; }
size() { wc -c < "$1" | tr -d ' '; }
# The line of the list for the charts of a state: "cells" for Maryland, as
# before there were more, and "cells-STATE" for each other one.
kind() {
  case $1 in
    maryland) echo cells;;
    california) echo cells-california;;
    *) die "no charts for the state $1: maryland or california";;
  esac
}

# FILE of the release, checked against SHA, into the cache. Gives its path.
get() {
  name=$1 want=$2
  case $name in */*|.*|"") die "a name of the list with a path: $name";; esac
  cache=${XDG_CACHE_HOME:-$HOME/.cache}/lookout-pictures
  mkdir -p "$cache"
  if [ ! -f "$cache/$name" ] || [ "$(sum "$cache/$name")" != "$want" ]; then
    curl -fsSL --proto-redir =https --retry 3 -o "$cache/$name.part" "$base/$name" || die "no $name at $base"
    got=$(sum "$cache/$name.part")
    [ "$got" = "$want" ] || { rm -f "$cache/$name.part"; die "$name has the sha256 $got, and the list says $want"; }
    mv "$cache/$name.part" "$cache/$name"
  fi
  echo "$cache/$name"
}

fetch() {
  [ -f "$list" ] || die "no list $list"
  e=$(entry set) || exit 1
  set -- $(printf '%s' "$e" | tr '\t' ' ')
  tar=$(get "$1" "$2")
  t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
  mkdir "$t/set"; tar -xf "$tar" -C "$t/set"
  # Each file of the set, with its sha256, and no other one.
  awk -F'\t' '$1 == "file" {print $2 "\t" $3}' "$list" > "$t/want"
  [ -s "$t/want" ] || die "the list names no picture"
  (cd "$t/set" && find . -type f | sed 's|^\./||' | sort) > "$t/have"
  cut -f1 "$t/want" | sort > "$t/named"
  cmp -s "$t/have" "$t/named" || die "the set has other files than the list: $(diff "$t/named" "$t/have" | grep '^[<>]' | head -3 | tr '\n' ' ')"
  while IFS="$(printf '\t')" read -r f s; do
    case $f in */*|.*) die "a name of the list with a path: $f";; esac
    got=$(sum "$t/set/$f")
    [ "$got" = "$s" ] || die "$f has the sha256 $got, and the list says $s"
  done < "$t/want"
  mkdir -p "$img"
  n=0
  while IFS="$(printf '\t')" read -r f s; do cp "$t/set/$f" "$img/$f"; n=$((n + 1)); done < "$t/want"
  # git ignores the pictures of the set, and this file, but no picture
  # that a person keeps in git beside them.
  { echo "# Written by docs/pictures.sh fetch: the pictures of the set $1."
    echo "/.gitignore"
    cut -f1 "$t/want" | sed 's|^|/|'; } > "$img/.gitignore"
  say "put $n pictures of $1 into $img"
}

cells() {
  [ $# = 1 ] || [ $# = 2 ] || die "name the folder: sh docs/pictures.sh cells DIR ?STATE?"
  k=$(kind "${2:-maryland}") || exit 1
  e=$(entry "$k") || exit 1
  set -- "$1" $(printf '%s' "$e" | tr '\t' ' ')
  zip=$(get "$2" "$3")
  mkdir -p "$1"
  (cd "$1" && unzip -qo "$zip")
  [ -d "$1/ENC_ROOT" ] || die "$2 has no ENC_ROOT"
  say "the charts of $2 are in $1/ENC_ROOT"
}

noaa_() {
  [ $# = 1 ] || [ $# = 2 ] || die "name the folder: sh docs/pictures.sh noaa DIR ?STATE?"
  state=${2:-maryland}
  k=$(kind "$state") || exit 1
  case $state in maryland) noaa=https://charts.noaa.gov/ENCs/MD_ENCs.zip;; california) noaa=https://charts.noaa.gov/ENCs/CA_ENCs.zip;; esac
  mkdir -p "$1"
  out=$1/cells-$state-$(date -u +%Y-%m-%d).zip
  curl -fsSL --proto =https --proto-redir =https --retry 3 -o "$out" "$noaa" || die "NOAA does not give $noaa"
  unzip -l "$out" | grep -q 'ENC_ROOT/' || die "$noaa has no ENC_ROOT"
  printf '%s\t%s\t%s\n' "$k" "$(basename "$out")" "$(sum "$out")"
}

# The smallest change that keeps a picture at most 200 KB: the size of the
# pictures (1500 wide, or 1870 high), then a lower quality until it fits.
convert_() {
  # Names of its own: a function of sh shares the names of its caller.
  cv_png=$1 cv_dir=$2
  im=magick; command -v magick > /dev/null || im=convert
  command -v "$im" > /dev/null || die "no ImageMagick: install it (apt install imagemagick)"
  cv_name=$(basename "$cv_png" .png)
  for q in 90 85 80 75 70 65 60 55 50; do
    "$im" "$cv_png" -resize '1500x1870>' -strip -quality "$q" "$cv_dir/$cv_name.webp"
    [ "$(size "$cv_dir/$cv_name.webp")" -gt "$most" ] || break
  done
  "$im" "$cv_png" -resize '1500x1500>' -strip -background white -flatten -define jpeg:extent=195kb "$cv_dir/$cv_name.jpg"
}

# share_ PNG DIR: share.jpg, the picture of a shared link, in the size that
# GitHub wants, 1280 x 640. A JPEG only, as each app reads it.
share_() {
  im=magick; command -v magick > /dev/null || im=convert
  command -v "$im" > /dev/null || die "no ImageMagick: install it (apt install imagemagick)"
  "$im" "$1" -resize '1280x640!' -strip -background white -flatten -define jpeg:extent=195kb "$2/share.jpg"
}

# svg_ SVG DIR: the SVG into DIR, with a JPEG in place of the one PNG inside.
# Base64 makes a file a third larger, so the JPEG has 140 KB at most.
svg_() {
  sv_in=$1 sv_dir=$2
  im=magick; command -v magick > /dev/null || im=convert
  command -v "$im" > /dev/null || die "no ImageMagick: install it (apt install imagemagick)"
  [ "$(grep -c 'href="data:image/png;base64,' "$sv_in")" = 1 ] || die "$(basename "$sv_in") needs one PNG inside"
  awk '{ p = index($0, "data:image/png;base64,"); if (p) { r = substr($0, p + 22); print substr(r, 1, index(r, "\"") - 1) } }' "$sv_in" | base64 -d > "$t/inner.png"
  "$im" "$t/inner.png" -resize '1500x1500>' -strip -background white -flatten -define jpeg:extent=140kb "$t/inner.jpg"
  base64 < "$t/inner.jpg" | tr -d '\n' > "$t/inner.b64"; echo >> "$t/inner.b64"
  awk -v f="$t/inner.b64" 'BEGIN { getline b < f }
    { p = index($0, "data:image/png;base64,"); if (p) { r = substr($0, p + 22); $0 = substr($0, 1, p - 1) "data:image/jpeg;base64," b substr(r, index(r, "\"")) } print }' \
    "$sv_in" > "$sv_dir/$(basename "$sv_in")"
}

pack() {
  [ $# = 3 ] || die "sh docs/pictures.sh pack IN OUT ID"
  in=$1 out=$2 id=$3
  case $id in *[!A-Za-z0-9.-]*|"") die "an ID of letters, digits, . and -: $id";; esac
  [ -d "$in" ] || die "no folder $in"
  mkdir -p "$out"; out=$(cd "$out" && pwd)
  t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
  mkdir "$t/set"
  for f in "$in"/*; do
    [ -f "$f" ] || continue
    case $f in
      */share.png) share_ "$f" "$t/set";;
      *.png) convert_ "$f" "$t/set";;
      *.svg) svg_ "$f" "$t/set";;
      *.webp|*.jpg) cp "$f" "$t/set/";;
      *) die "no picture: $f";;
    esac
  done
  ls "$t/set" | grep -q . || die "no picture in $in"
  # The book uses the JPEG of each WebP (docs/README.md).
  for f in "$t/set"/*.webp; do [ ! -f "$f" ] || [ -f "${f%.webp}.jpg" ] || die "$(basename "$f") has no JPEG beside it"; done
  for f in "$t/set"/*; do [ "$(size "$f")" -le "$most" ] || die "$(basename "$f") has $(size "$f") bytes, more than 200 KB"; done
  # The state of the charts of CELLS, from the name that noaa gives them.
  new=
  if [ -n "${CELLS:-}" ]; then
    state=$(basename "$CELLS" | sed -n 's/^cells-\([a-z]*\)-.*\.zip$/\1/p')
    [ -n "$state" ] || die "CELLS=$CELLS: the name is no cells-STATE-DATE.zip"
    new=$(kind "$state") || exit 1
  fi
  name=pictures-$id.tar
  # The same pictures give the same file.
  (cd "$t/set" && ls | LC_ALL=C sort | tar --mtime=@0 --owner=0 --group=0 --numeric-owner --format=ustar -cf "$out/$name" -T -)
  {
    printf '# The pictures of the guide: sh docs/pictures.sh fetch puts them into\n'
    printf '# docs/docs/img. The job "Pictures" made this list.\n'
    printf 'set\t%s\t%s\n' "$name" "$(sum "$out/$name")"
    # The charts of each state: those of the list of before, and the new
    # ones of CELLS in place of the ones of its state.
    {
      [ -z "$new" ] || printf '%s\t%s\t%s\n' "$new" "$(basename "$CELLS")" "$(sum "$CELLS")"
      [ ! -f "$list" ] || awk -F'\t' -v new="$new" '$1 ~ /^cells(-|$)/ && $1 != new' "$list"
    } | LC_ALL=C sort
    (cd "$t/set" && ls | LC_ALL=C sort) | while read -r f; do printf 'file\t%s\t%s\n' "$f" "$(sum "$t/set/$f")"; done
  } > "$t/pictures.tsv"
  # The list of before can be this same file.
  mv "$t/pictures.tsv" "$out/pictures.tsv"
  say "$out/$name: $(ls "$t/set" | wc -l | tr -d ' ') pictures, $(size "$out/$name") bytes"
}

case ${1:-} in
  fetch) fetch;;
  cells) shift; cells "$@";;
  noaa) shift; noaa_ "$@";;
  pack) shift; pack "$@";;
  *) die "usage: sh docs/pictures.sh fetch, cells DIR, noaa DIR, or pack IN OUT ID";;
esac
