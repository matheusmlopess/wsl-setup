#!/usr/bin/env bash
# Also run by the fresh-shell check. In that case PATH comes from shell startup.
set -euo pipefail

probe() {
  local tier=$1 cmd=$2 empty_home=$3 arg=${4:---version} path version rc
  if ! path=$(type -P "$cmd"); then
    printf '[%s] %s missing from PATH\n' "$tier" "$cmd"
  elif [[ $empty_home == - ]]; then
    printf '[FOUND] %s on PATH\n' "$cmd"
    return 0
  elif version=$(timeout -k 2s 10s env -i HOME="$empty_home" PATH="$PATH" LANG=C TERM=dumb CI=true "$path" "$arg" 2>/dev/null); then
    if [[ $cmd == node || $cmd == npm ]] && [[ $version =~ ^v?[0-9]+\.[0-9]+\.[0-9]+([+-][a-zA-Z0-9.-]+)?$ ]]; then
      printf '[OK] %s %s\n' "$cmd" "$version"
    else
      printf '[OK] %s starts\n' "$cmd"
    fi
    return 0
  else
    rc=$?
    printf '[%s] %s found but failed to start (exit %s)\n' "$tier" "$cmd" "$rc"
  fi
  [[ $tier != REQUIRED ]]
}

check_commands() {
  local probe_home=$1 project=$2 cmd entry rest file rc=0
  for cmd in bash curl git zsh cmp jq rg python3; do
    probe REQUIRED "$cmd" "$probe_home" || rc=1
  done
  for cmd in node npm gh claude; do
    probe OPTIONAL "$cmd" "$probe_home"
  done
  for file in npm-globals python-globals; do
    while read -r entry rest || [[ $entry ]]; do
      [[ $entry && $entry != \#* ]] || continue
      cmd=${entry##*:}
      probe OPTIONAL "$cmd" "$probe_home"
    done < <(cat -- "$project/$file.txt"
             overlay="${XDG_CONFIG_HOME:-$HOME/.config}/wsl-setup/inventory/$file.txt"
             if [[ -f $overlay && ! -L $overlay ]]; then printf '\n'; cat -- "$overlay"; fi)
  done
  return "$rc"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  printf '[INFO] Startup reached the command probes\n'
  check_commands "$@"
fi
