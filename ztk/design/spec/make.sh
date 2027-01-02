#!/bin/sh
# Makes the PDF of each .spec file, or of those that you name:
#     ZTK=ztk CHROMIUM=chromium FONT=InterVariable.ttf ./make.sh FOLDER ?FILE.spec ...?
cd "$(dirname "$0")" || exit 1
out=${1:?the folder for the PDF files}; shift
[ $# -gt 0 ] || set -- *.spec
mkdir -p "$out"
for f in "$@"; do
    "${ZTK:-ztk}" --headless --scale 2 --allow file,exec,channels,env tool/make.tcl "$f" "$out" "${CHROMIUM:-chromium}" "${FONT:?the file InterVariable.ttf, in assets/fonts of ztk}" >"$out/$(basename "$f").txt" 2>&1 &
    all="$all $!:$f"
done
bad=0
for one in $all; do
    wait "${one%%:*}" || bad=1
    echo "== ${one#*:}"; cat "$out/$(basename "${one#*:}").txt"
done
exit $bad
