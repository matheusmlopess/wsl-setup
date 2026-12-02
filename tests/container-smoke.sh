#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
images=(ubuntu:24.04 fedora:44 archlinux:base registry.opensuse.org/opensuse/tumbleweed:latest)
if (( $# )); then images=("$@"); fi

# Give the entire run a stable set of sources, including uncommitted changes.
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
chmod 755 "$fixture"
cp -R "$root"/{setup.sh,check.sh,teardown.sh,packages-desired.txt,packages.txt,npm-globals.txt,python-globals.txt,lib,dotfiles,tests} "$fixture/"

status=0
for image in "${images[@]}"; do
  printf '\n== %s ==\n' "$image"
  if ! docker run --rm -v "$fixture:/project:ro" "$image" /bin/bash /project/tests/smoke.sh container; then
    status=1
  fi
done
exit "$status"
