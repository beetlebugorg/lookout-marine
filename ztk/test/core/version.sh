#!/bin/sh
# `lookout --version`: the line for a report, with no window and no file.
#     test/core/version.sh zig-out/bin/lookout [ZIG]
# With ZIG, it also builds tools/build-text.zig and looks at each line that it can write.
set -e
here=$(cd "$(dirname "$0")" && pwd)
app=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
zig=$2
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
bad=0
is() { [ "$2" = "$3" ] && return; echo "version: $1: \"$2\", and it should be \"$3\""; bad=1; }
like() { echo "$2" | grep -Eq "$3" && return; echo "version: $1: \"$2\" is not like $3"; bad=1; }

# With no display and a home folder that is empty. The app would stop here, or write its settings.
mkdir "$t/home"
out=$(cd "$t/home" && env -u DISPLAY -u WAYLAND_DISPLAY -u ZTK_HEADLESS HOME="$t/home" XDG_CONFIG_HOME="$t/home/c" XDG_DATA_HOME="$t/home/d" XDG_CACHE_HOME="$t/home/k" "$app" --version 2>"$t/err")
like "the program" "$out" '^Lookout Marine (Build of .*|.* \(.*\)|Commit not known)$'
is "one line" "$(echo "$out" | wc -l | tr -d ' ')" 1
is "the errors" "$(cat "$t/err")" ""
is "files in the home folder" "$(find "$t/home" -mindepth 1)" ""

if [ -n "$zig" ]; then
  "$zig" build-exe "$here/../../tools/build-text.zig" "-femit-bin=$t/text" --cache-dir "$t/cache"
  git() { command git -c user.name=Test -c user.email=test@example.org -c commit.gpgsign=false "$@"; }
  day='[0-9]{4}-[0-9]{2}-[0-9]{2}, [0-9a-f]{7,}'
  mkdir "$t/repo" "$t/repo/ztk" "$t/plain"
  cd "$t/plain"
  is "no git" "$("$t/text" 1.0.0)" "1.0.0 (commit not known)"
  is "no git and no version" "$("$t/text")" "Commit not known"
  cd "$t/repo/ztk"
  git init -q .. && echo a > build.zig && echo a > ../file && git add -A .. && git commit -qm one
  like "a clean folder" "$("$t/text" 1.0.0)" "^1\.0\.0 \($day\)\$"
  like "a clean folder and no version" "$("$t/text")" "^Build of $day\$"
  echo b > ../file
  like "a change outside of ztk" "$("$t/text" 1.0.0)" "^1\.0\.0 \($day, with changes\)\$"
  git checkout -q ../file; echo c > new.tcl
  like "a new file" "$("$t/text")" "^Build of $day, with changes\$"
  # A source with no git, in the folder of another repository
  rm new.tcl; mkdir ../other; echo a > ../other/build.zig; cd ../other
  is "the repository of somebody else" "$("$t/text" 1.0.0)" "1.0.0 (commit not known)"
fi
[ $bad = 0 ] && echo "version: $out"
exit $bad
