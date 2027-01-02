#!/usr/bin/env bash
# A draft release of Lookout for the testers, built on our own computers.
#
# The workflow release.yml builds at GitHub, from a tag. The repository is
# public, so the code of a version is public from the push on. This is for a
# version whose code must wait: only the finished files go to GitHub, into a
# draft that the public does not see. It makes no tag and pushes nothing.
#
# Usage:
#   scripts/draft-release.sh build VERSION       makes the files that this computer can make,
#                                                in a fresh checkout of the commit
#   scripts/draft-release.sh check VERSION       looks whether all are there, and shows them
#   scripts/draft-release.sh send VERSION POST   puts them into the draft
#
# The files of all computers go into one folder, DRAFT_DIR, or else
# zig-out/draft/VERSION. An x86-64 Linux, as scripts/package-linux.sh wants it,
# makes those of Linux and Windows, and a Mac with Apple silicon the dmg. Copy the
# files of the other computer there, and add the lines of its made.txt. All must
# come from one commit.
#
# Who builds also posts the lines of made.txt, and who sends compares them, so nobody
# changes a file on its way.
#
# WITHOUT="NAME ..." leaves files out on purpose. Each draft needs its own typed
# yes of the owner, and POST is the number of the post where it stands.
#
# A pin of tile57, charttable, or ztk can name a commit that is not on GitHub. Then
# a checkout with this commit must lie beside this one, such as ../tile57: the
# build takes it from there, and the hash of the pin says that it is the right one.
#
# The dmg needs the keys of scripts/package-mac.sh. Without them the app starts
# only on the Mac that built it, so this makes no dmg for others then.
set -euo pipefail
repo=beetlebugorg/lookout-marine
# The Zig of scripts/try-on-a-mac.sh is not in the fresh checkout.
mac_zig=$(cd "$(dirname "$0")/.." && pwd)/zig-out/tools/zig-aarch64-macos-0.17.0/zig
if [ -z "${ZIG:-}" ] && [ -x "$mac_zig" ]; then export ZIG=$mac_zig; fi
zig=${ZIG:-zig}

names() {
  echo "LookoutMarine-$version-macos-arm64.dmg"
  echo "LookoutMarine-$version-linux-x86_64.tar.gz"
  echo "LookoutMarine-$version-linux-aarch64.tar.gz"
  echo "LookoutMarine-$version-linux-x86_64.flatpak"
  echo "lookout-marine_${version}_amd64.deb"
  echo "lookout-marine_${version}_arm64.deb"
  echo "LookoutMarine-$version-windows-x64.zip"
}

notes() {
  [ -s "docs/releases/$tag.md" ] || die "there are no notes: docs/releases/$tag.md"
  cat "docs/releases/$tag.md"
}

# Gives the packages of the pins to Zig, from the checkouts beside this one. Zig
# finds a package by its hash, and then asks GitHub for nothing.
pins() {
  local beside; beside=$(dirname "$top")
  local cache name pin hash got tmp
  cache=$("$zig" env | sed -n 's/.*global_cache_dir[" =:]*"\([^"]*\)".*/\1/p')
  [ -n "$cache" ] || die "$zig env does not name its cache"
  while read -r name pin hash; do
    if [ -e "$cache/p/$hash" ] || [ -e "$cache/p/$hash.tar.gz" ]; then continue; fi
    git -C "$beside/$name" cat-file -e "$pin^{commit}" 2> /dev/null || { echo "$name $pin: no checkout beside this one has it, so Zig asks GitHub"; continue; }
    echo "==> $name $pin from ../$name"
    tmp=$(mktemp -d)
    git -C "$beside/$name" archive --prefix="$name/" "$pin" | tar -xf - -C "$tmp"
    got=$("$zig" fetch "$tmp/$name")
    rm -rf "$tmp"
    [ "$got" = "$hash" ] || die "$name $pin has the hash $got, and the pin says $hash"
  done < <(cat build.zig.zon ztk/build.zig.zon | awk '
    /url = "git\+https:\/\/github.com\/beetlebugorg\// { split($0, p, /[#"]/); url = p[2]; sub(/\?.*/, "", url); sub(/.*\//, "", url); pin = p[3] }
    /hash = "/ && pin { split($0, p, "\""); print url, pin, p[2]; pin = "" }')
}

build() {
  notes > /dev/null
  case $(uname -sm) in "Darwin arm64"|"Linux x86_64") ;; *) die "nothing to build on $(uname -sm)" ;; esac
  [ "$(uname -s)" != Darwin ] || [ -n "${APPLE_TEAM_ID:-}" ] \
    || die "a dmg for others needs the keys of scripts/package-mac.sh. A draft without it: WITHOUT=\"LookoutMarine-$version-macos-arm64.dmg\""
  local flatpak=LookoutMarine-$version-linux-x86_64.flatpak
  if [ "$(uname -s)" = Linux ] && ! left_out "$flatpak"; then
    command -v flatpak-builder > /dev/null || die "the Flatpak needs flatpak-builder, see scripts/package-flatpak.sh. A draft without it: WITHOUT=\"$flatpak\""
  fi
  pins
  if [ "$(uname -s)" = Darwin ]; then
    sh scripts/package-mac.sh "$version" "$(git rev-list --count HEAD)"
    says zig-out/mac/LookoutMarine.app/Contents/MacOS/LookoutMarine
    ready "LookoutMarine-$version-macos-arm64.dmg"
    return
  fi
  local arch deb tree
  for arch in x86_64 aarch64; do
    echo "==> Linux $arch"
    scripts/package-linux.sh "$version" "$arch"
    # The files for the other kind have a folder of their own.
    tree=zig-out/linux-package; [ $arch = x86_64 ] || tree=$tree-$arch
    says "$tree/tree/usr/lib/lookout-marine/lookout"
    deb=amd64; [ $arch = x86_64 ] || deb=arm64
    ready "LookoutMarine-$version-linux-$arch.tar.gz"
    ready "lookout-marine_${version}_$deb.deb"
  done
  # Its builder makes only the kind of this machine.
  if ! left_out "$flatpak"; then
    echo "==> Flatpak"
    scripts/package-flatpak.sh "$version"
    ready "$flatpak"
  fi
  echo "==> Windows"
  sh scripts/package-windows.sh "$version"
  says ztk/zig-out/package/LookoutMarine/LookoutMarine.exe
  ready "LookoutMarine-$version-windows-x64.zip"
}

die() { echo "draft-release: $*" >&2; exit 1; }
usage() { sed -n '/^# Usage/,/^$/s/^# \{0,1\}//p' "$0" >&2; exit 2; }
sums() { if command -v sha256sum > /dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }

step=${1:-} version=${2:-} post=${3:-}
case $step in build|check|send) ;; *) usage ;; esac
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+-[a-z]+[0-9]+$ ]] \
  || die "a draft is for a version before a release, such as 1.0.0-prebeta1, and not '$version'"
cd "$(dirname "$0")/.."
top=$PWD
tag=v$version
out=${DRAFT_DIR:-$top/zig-out/draft/$version}
commit=$(git rev-parse HEAD)
[ -z "$(git status --porcelain --untracked-files=no)" ] || die "there are changes here that are in no commit"

# The program must say the version, so a file of another build does not pass.
says() { LC_ALL=C grep -aqF "$version" "$1" || die "$1 does not say the version $version"; }

# One file more that is ready. The list says from which commit it comes.
ready() {
  local name; name=$(basename "$1")
  mkdir -p "$out"
  [ "$1" -ef "$out/$name" ] || cp "$1" "$out/$name"
  touch "$out/made.txt"
  { grep -v " $name\$" "$out/made.txt" || :; echo "$commit $(sums "$out/$name" | cut -d ' ' -f 1) $name"; } > "$out/made.new"
  mv "$out/made.new" "$out/made.txt"
  echo "ready: $out/$name"
}

left_out() { case " ${WITHOUT:-} " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }

# All files are there, each one as it was made, and all from this commit.
check() {
  local name bad=0 line
  files=()
  for name in $(names); do
    if left_out "$name"; then echo "left out on purpose: $name"; continue; fi
    files+=("$name")
    if [ ! -s "$out/$name" ]; then echo "missing: $name"; bad=1; continue; fi
    line=$(grep " $name\$" "$out/made.txt" 2> /dev/null || :)
    if [ -z "$line" ]; then echo "no word of its commit: $name"; bad=1; continue; fi
    [ "${line%% *}" = "$commit" ] || { echo "of another commit, ${line%% *}: $name"; bad=1; }
    [ "$(sums "$out/$name" | cut -d ' ' -f 1)" = "$(echo "$line" | cut -d ' ' -f 2)" ] || { echo "changed since its build: $name"; bad=1; }
  done
  for name in ${WITHOUT:-}; do names | grep -xF "$name" > /dev/null || { echo "WITHOUT names no file of this version: $name"; bad=1; }; done
  for name in "$out"/*; do
    name=$(basename "$name")
    case $name in made.txt|SHA256SUMS|notes.md|'*') continue ;; esac
    printf '%s\n' ${files[@]+"${files[@]}"} | grep -xF "$name" > /dev/null || { echo "no file of this version: $name"; bad=1; }
  done
  [ $bad = 0 ] || die "the draft is not complete. Build the rest on the other computers, and put their files into $out. Add their made.txt to the one there."
  [ ${#files[@]} -gt 0 ] || die "no file is left"
  (cd "$out" && sums "${files[@]}" > SHA256SUMS)
  { echo "**This draft is for the testers only. Please do not publish it:** its code is not on GitHub yet, and a release is made from a tag."
    echo; notes; } > "$out/notes.md"
  echo; (cd "$out" && ls -l "${files[@]}" SHA256SUMS | awk '{ print $5, $NF }'); echo
  echo "$tag from $commit: all files are there"
}

# Puts the files into a draft for this commit. It makes no tag, and it pushes no code.
send() {
  [[ $post =~ ^[0-9]+$ ]] || die "name the post with the typed yes of the owner to this draft: $0 send $version POST"
  local said draft= why
  why=$(mktemp)
  if gh api "repos/$repo/git/ref/tags/$tag" > /dev/null 2> "$why"; then die "the tag $tag is on GitHub already. Take the next number."; fi
  grep -q 'HTTP 404' "$why" || { cat "$why" >&2; die "GitHub did not say whether the tag is there"; }
  # A release that somebody publishes puts its tag on this commit. Without the
  # commit, GitHub would take the newest one of main.
  gh api "repos/$repo/commits/$commit" --jq .sha > "$why" 2>&1 && [ "$(cat "$why")" = "$commit" ] \
    || { cat "$why" >&2; die "GitHub did not show the commit $commit. Push it first, to a branch."; }
  rm "$why"
  # A draft has no address of its own, so it comes from the list. Only who may write sees it there.
  said=$(gh api --paginate "repos/$repo/releases?per_page=100" --jq ".[] | select(.tag_name == \"$tag\") | .draft") \
    || die "GitHub did not give the list of the releases"
  case $said in
    '') ;;
    true) draft=1 ;;
    *) die "there is a release $tag that is public, or more than one. Look at https://github.com/$repo/releases" ;;
  esac
  local all=() name
  for name in "${files[@]}" SHA256SUMS; do all+=("$out/$name"); done
  if [ -n "$draft" ]; then
    gh release upload "$tag" "${all[@]}" --clobber --repo "$repo"
    gh release edit "$tag" --target "$commit" --draft --prerelease --notes-file "$out/notes.md" --repo "$repo"
  else
    gh release create "$tag" "${all[@]}" --target "$commit" --draft --prerelease --title "$tag" --notes-file "$out/notes.md" --repo "$repo"
  fi
  echo "the draft $tag is at https://github.com/$repo/releases, by the yes in >>$post"
}

# Builds in a fresh checkout of the commit, which goes away at the end. A file that is
# in no commit, such as a note or a damaged package of zig-pkg, gets into no package so.
build_fresh() {
  mkdir -p "$top/zig-out/draft"
  work=$(mktemp -d "$top/zig-out/draft/build.XXXXXX")
  trap 'git -C "$top" worktree remove --force "$work"' EXIT
  git -c core.hooksPath=/dev/null worktree add --quiet --detach "$work" "$commit"
  cd "$work"
  build
}

case $step in
  build) build_fresh ;;
  check) check ;;
  send) check; send ;;
esac
