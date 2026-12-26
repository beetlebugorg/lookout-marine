#!/bin/sh
# No line of plugins/interface.txt changes after a release: compares the file with the
# one of the last release tag, or of the tag TAG. For CI, in the folder ztk.
#     sh plugins/interface.sh ?TAG?
set -eu
file=plugins/interface.txt
last=${1:-$(git -c versionsort.suffix=- tag --list 'v*' --sort=-version:refname | head -1)}
[ -n "$last" ] || { echo "there is no release tag here" >&2; exit 1; }
git cat-file -e "$last:./$file" 2> /dev/null || { echo "$last has no $file"; exit 0; }
old=$(git show "$last:./$file")
if printf '%s\n' "$old" | grep -q '^# open:'; then echo "the interface of $last can change"; exit 0; fi
gone=$(printf '%s\n' "$old" | grep -v '^#' | grep -Fxv -f "$file" || :)
[ -z "$gone" ] || { printf 'these lines of %s changed or are gone:\n%s\n' "$last" "$gone"; exit 1; }
if grep -q '^# open:' "$file"; then echo "the interface stands since $last, so it is not open"; exit 1; fi
echo "each line of $last is there"
