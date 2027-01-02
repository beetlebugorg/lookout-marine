#!/usr/bin/env bash
# The checks of scripts/draft-release.sh and of the last step of release.yml, with made-up files, a false Zig, and a
# false gh. It sends nothing:
#
#   scripts/draft-release-test.sh
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
bad=0 v=1.0.0-prebeta1
# NAME WANTED-EXIT WANTED-WORDS COMMAND ...
is() {
  local name=$1 want=$2 words=$3 rc=0; shift 3
  said=$("$@" 2>&1 < /dev/null) || rc=$?
  if [ $rc = "$want" ] && [[ $said == *"$words"* ]]; then echo "ok   $name"; else echo "FAIL $name: exit $rc, $said"; bad=1; fi
}
sum() { if command -v sha256sum > /dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d ' ' -f 1; }

mkdir -p "$t/repo/scripts" "$t/repo/tools" "$t/repo/docs/releases" "$t/bin" "$t/files"
cp "$here/draft-release.sh" "$t/repo/scripts/"
echo 'puts "The notes."' > "$t/repo/tools/changelog.tcl"
echo 'The notes.' > "$t/repo/docs/releases/v$v.md"
cd "$t/repo"
git init -q; git add -A; git -c user.name=t -c user.email=t -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm one
# TAG, RELEASE, and COMMIT say what GitHub has. Each call goes into the log.
cat > "$t/bin/gh" <<'END'
#!/bin/sh
echo "$*" >> "$LOG"
case "$*" in
  *git/ref/tags*) case ${TAG:-} in yes) exit 0 ;; broken) echo 'HTTP 502' >&2; exit 1 ;; *) echo 'gh: Not Found (HTTP 404)' >&2; exit 1 ;; esac ;;
  *"/commits/"*) case ${COMMIT:-} in no) echo 'gh: No commit found (HTTP 422)' >&2; exit 1 ;; other) echo 0123456789 ;; *) git rev-parse HEAD ;; esac ;;
  *releases?per_page*) [ "${RELEASE:-}" = broken ] && exit 1; echo "${RELEASE:-}" ;;
esac
END
chmod +x "$t/bin/gh"
export PATH="$t/bin:$PATH" LOG="$t/log" DRAFT_DIR="$t/files"
draft() { scripts/draft-release.sh "$@"; }

is "a version of a release is refused" 1 "before a release" draft check 1.0.0
is "a wrong word shows the help" 2 "draft-release.sh send VERSION POST" draft publish $v
is "no file is there" 1 "missing: " draft check $v
names=$(draft check $v 2> /dev/null | sed -n 's/^missing: //p' || :)
commit=$(git rev-parse HEAD)
fill() { rm -rf "$t/files"; mkdir "$t/files"; for n in $names; do echo "$n" > "$t/files/$n"; echo "$commit $(sum "$t/files/$n") $n" >> "$t/files/made.txt"; done; }
one=$(echo "$names" | head -1)
fill
is "all files are there" 0 "all files are there" draft check $v
is "the list of the sums has each file" 0 "$(echo "$names" | wc -l | tr -d ' ')" sh -c "wc -l < '$t/files/SHA256SUMS'"
is "the notes say for whom it is" 0 "for the testers only" cat "$t/files/notes.md"
is "a second check says the same" 0 "all files are there" draft check $v
echo more >> "$t/files/$one"
is "a file that changed after its build" 1 "changed since its build: $one" draft check $v
fill; rm "$t/files/$one"
is "a file is missing" 1 "missing: $one" draft check $v
is "and it is left out on purpose" 0 "left out on purpose: $one" env WITHOUT="$one" scripts/draft-release.sh check $v
is "and it is not in the list then" 1 "" grep -F "$one" "$t/files/SHA256SUMS"
is "WITHOUT with a wrong name" 1 "names no file of this version" env WITHOUT=other scripts/draft-release.sh check $v
fill; echo x > "$t/files/other.zip"
is "a file that nobody named" 1 "no file of this version: other.zip" draft check $v
fill; sed -i.old "1s/^$commit/0123456789/" "$t/files/made.txt"; rm "$t/files/made.txt.old"
is "a file of another commit" 1 "of another commit, 0123456789: $one" draft check $v
fill; echo >> tools/changelog.tcl
is "a change that is in no commit" 1 "in no commit" draft check $v
git checkout -q tools/changelog.tcl

: > "$LOG"
is "no draft without the post with the yes" 1 "typed yes of the owner" draft send $v
is "the tag is there already" 1 "is on GitHub already" env TAG=yes scripts/draft-release.sh send $v 7
is "GitHub gives no answer about the tag" 1 "did not say" env TAG=broken scripts/draft-release.sh send $v 7
is "GitHub gives no list" 1 "did not give the list" env RELEASE=broken scripts/draft-release.sh send $v 7
is "a public release stays as it is" 1 "that is public" env RELEASE=false scripts/draft-release.sh send $v 7
is "the commit is not on GitHub" 1 "Push it first" env COMMIT=no scripts/draft-release.sh send $v 7
is "GitHub names another commit" 1 "Push it first" env COMMIT=other scripts/draft-release.sh send $v 7
is "until here nothing went out" 1 "" grep '^release' "$LOG"
is "the draft" 0 ">>7" draft send $v 7
is "it is a draft, with all files" 0 "release create v$v" grep '^release create.*SHA256SUMS .*--draft --prerelease' "$LOG"
is "its tag will be on the commit of the files" 0 "--target $commit" grep '^release create' "$LOG"
: > "$LOG"
is "a second try" 0 ">>7" env RELEASE=true scripts/draft-release.sh send $v 7
is "fills the same draft" 0 "--draft" grep '^release edit' "$LOG"
is "for the commit of the files" 0 "--target $commit" grep '^release edit' "$LOG"
is "and makes no second one" 1 "" grep '^release create' "$LOG"

# The step "Release" of release.yml: it makes a release, fills a draft, and never touches a public one.
mkdir -p "$t/step/bin" "$t/step/dist"; echo x > "$t/step/dist/x"
awk '/^      - name: Release$/ {f = 1} f && /^  [a-z]/ {exit} r {sub(/^          /, ""); print} f && /^        run: \|$/ {r = 1}' "$here/../.github/workflows/release.yml" > "$t/step/run.sh"
cat > "$t/step/bin/gh" <<'END'
#!/bin/sh
echo "$*" >> "$LOG"
if [ "$1 $2" = "release view" ]; then [ -n "$DRAFT" ] || exit 1; echo "$DRAFT"; fi
END
chmod +x "$t/step/bin/gh"
step() { : > "$LOG"; (cd "$t/step" && DRAFT=$1 GITHUB_REF_NAME=v$v PATH="$t/step/bin:$PATH" bash -e run.sh); }
is "the workflow makes a release" 0 "" step ""
is "with its files" 0 "dist/x --prerelease --verify-tag" grep '^release create' "$LOG"
is "the workflow fills a draft" 0 "" step true
is "and makes no other one" 0 "release upload v$v dist/x --clobber" grep -v '^release view' "$LOG"
is "the workflow stops at a public release" 1 "is public" step false
is "and writes nothing there" 1 "" grep -v '^release view' "$LOG"

# The build, with a false Zig and false packages, on a made-up x86-64 Linux. A note that
# is in no commit lies in the folder.
cat > "$t/bin/uname" <<'END'
#!/bin/sh
case $1 in -sm) echo "Linux x86_64" ;; -s) echo Linux ;; -m) echo x86_64 ;; *) echo Linux ;; esac
END
cat > "$t/bin/zig" <<'END'
#!/bin/sh
echo '.global_cache_dir = "/nowhere",'
END
cat > scripts/package-linux.sh <<'END'
#!/bin/sh
[ "$2" = x86_64 ] && tree=zig-out/linux-package deb=amd64 || tree=zig-out/linux-package-$2 deb=arm64
mkdir -p $tree/tree/usr/lib/lookout-marine
[ "$2" = aarch64 ] && [ -n "$OLD" ] && echo 0.9.0 > $tree/tree/usr/lib/lookout-marine/lookout || echo "$1" > $tree/tree/usr/lib/lookout-marine/lookout
tar -czf "LookoutMarine-$1-linux-$2.tar.gz" ztk/app; echo deb > "lookout-marine_$1_$deb.deb"
END
printf '#!/bin/sh\nexit 0\n' > "$t/bin/flatpak-builder"
cat > scripts/package-flatpak.sh <<'END'
#!/bin/sh
[ -f "LookoutMarine-$1-linux-x86_64.tar.gz" ] && echo flatpak > "LookoutMarine-$1-linux-x86_64.flatpak"
END
cat > scripts/package-windows.sh <<'END'
mkdir -p ztk/zig-out/package/LookoutMarine; echo "$1" > ztk/zig-out/package/LookoutMarine/LookoutMarine.exe
echo zip > "LookoutMarine-$1-windows-x64.zip"
END
chmod +x "$t"/bin/* scripts/*.sh
mkdir -p ztk/app; echo code > ztk/app/main.tcl; touch build.zig.zon ztk/build.zig.zon
printf 'zig-out/\nNOTES*\n' > .gitignore
git add -A; git -c user.name=t -c user.email=t -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm two
rm -rf "$t/files"
echo secret > ztk/app/NOTES.txt; echo secret > ztk/app/other.txt
is "it builds" 0 "ready: " draft build $v
is "the Flatpak too" 0 "flatpak" cat "$t/files/LookoutMarine-$v-linux-x86_64.flatpak"
is "a file that is in no commit is in no package" 1 "" sh -c "tar -tzf '$t/files/LookoutMarine-$v-linux-x86_64.tar.gz' | grep -E 'NOTES|other'"
is "the ones of the commit are" 0 "main.tcl" tar -tzf "$t/files/LookoutMarine-$v-linux-x86_64.tar.gz"
is "an ARM program of another version" 1 "linux-package-aarch64/tree/usr/lib/lookout-marine/lookout does not say" env OLD=1 scripts/draft-release.sh build $v
rm -rf "$t/files"
is "a build without the Flatpak on purpose" 0 "ready: " env WITHOUT="LookoutMarine-$v-linux-x86_64.flatpak" scripts/draft-release.sh build $v
is "makes none" 1 "" test -e "$t/files/LookoutMarine-$v-linux-x86_64.flatpak"
is "the fresh checkout is gone" 0 "1" sh -c "test \$(git worktree list | wc -l) = 1 && test -z \"\$(ls zig-out/draft)\" && echo 1"
exit $bad
