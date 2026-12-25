#!/bin/sh
# Installs the newest nightly package of Lookout that started in its trial.
#
#   scripts/pi-nightly.sh             from GitHub
#   scripts/pi-nightly.sh FILE.deb    from a stick, with FILE.deb.sha256 beside it
#
# From GitHub it needs gh (sudo apt install gh), and one time gh auth login:
# GitHub gives the artifact of a run only to a person who is logged in, also
# in a public repository. There is no key in this script.
set -eu
deb=${1:-}
if [ -z "$deb" ]; then
  tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
  of=repos/beetlebugorg/lookout-marine/actions/artifacts
  # Only a run on main of this repository: a fork can use the same name.
  newest=$(gh api "$of?name=lookout-pi-nightly&per_page=100" --jq '[.artifacts[]
    | select((.expired | not) and .workflow_run.head_branch == "main"
      and .workflow_run.head_repository_id == .workflow_run.repository_id)]
    | max_by(.created_at) | select(.) | "\(.id) \(.digest)"')
  [ -n "$newest" ] || { echo 'GitHub has no nightly package now' >&2; exit 1; }
  gh api "$of/${newest%% *}/zip" > "$tmp/zip"
  echo "${newest##*sha256:}  $tmp/zip" | sha256sum -c --quiet -
  python3 -m zipfile -e "$tmp/zip" "$tmp"
  deb=$(ls "$tmp"/*.deb)
fi
cd "$(dirname "$deb")" && deb=$(basename "$deb")
sha256sum -c "$deb.sha256"
sudo apt-get install "./$deb"
