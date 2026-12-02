#!/usr/bin/env bash
set -euo pipefail
umask 077

DRY_RUN=false
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=true ;;
    -h|--help) printf 'Usage: bash teardown.sh [--dry-run]\n'; exit 0 ;;
    *) printf 'Usage: bash teardown.sh [--dry-run]\n' >&2; exit 2 ;;
  esac
done
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/common.sh"

if [[ ! -d $STATE_DIR ]]; then
  note "No managed setup state. Older runs have no ownership record. Review backups manually."
  exit 0
fi
(( EUID != 0 )) || "$DRY_RUN" || die 'Run teardown as the user who ran setup.'
lock_state

if [[ -f $STATE_DIR/shell ]]; then
  mapfile -t shells < "$STATE_DIR/shell"
  (( ${#shells[@]} == 2 )) || die 'Invalid recorded shell state.'
  current=$(default_shell)
  if [[ $current == "${shells[1]}" ]]; then
    run chsh -s "${shells[0]}"
    run mv -- "$STATE_DIR/shell" "$STATE_DIR/shell.last"
  elif [[ $current == "${shells[0]}" ]]; then
    run mv -- "$STATE_DIR/shell" "$STATE_DIR/shell.last"
  else
    note "Preserved login shell $current. Recorded previous shell: ${shells[0]}"
  fi
fi

for name in "${MANAGED_FILES[@]}"; do
  record="$STATE_DIR/files/$name"
  dst="$HOME/$name"
  [[ -d $record ]] || continue
  if [[ -f $dst && ! -L $dst && $(file_digest "$dst") == "$(cat "$record/installed")" ]]; then
    if [[ -f $record/original ]]; then
      run replace_file "$record/original" "$dst"
    else
      run rm -- "$dst"
    fi
  elif [[ ! -L $dst && -f $dst && -f $record/original ]] && cmp -s "$dst" "$record/original"; then
    :
  elif [[ ! -e $dst && ! -L $dst && ! -f $record/original ]]; then
    :
  else
    note "Preserved locally changed $dst. Backup and record: $record"
    continue
  fi
  if "$DRY_RUN"; then
    printf '[dry-run] Archive record and retain backup for %s\n' "$name"
  else
    mkdir -p -- "$STATE_DIR/backups"
    archive=$(mktemp -d "$STATE_DIR/backups/${name}.$(date +%Y%m%d%H%M%S).XXXXXXXX")
    mv -T -- "$record" "$archive/record"
    printf 'Retained record at %s\n' "$archive/record"
  fi
done

status=0
for manager in npm pipx; do
  if [[ $manager == npm ]]; then
    manifest=npm-globals
    options=(uninstall --global --prefix "$TOOL_PREFIX")
  else
    manifest=python-globals
    options=(uninstall)
  fi
  while IFS= read -r entry; do
    pkg=${entry%%:*}
    if [[ $manager == npm ]]; then
      [[ -d $TOOL_PREFIX/lib/node_modules/$pkg ]] || continue
    else
      [[ -d $PIPX_HOME/venvs/$pkg ]] || continue
    fi
    if has "$manager" || "$DRY_RUN"; then
      run "$manager" "${options[@]}" "$pkg" || status=1
    else
      note "Cannot remove $pkg from the project tool directory: $manager is unavailable."
      status=1
    fi
  done < <(tool_entries "$SCRIPT_DIR/$manifest.txt")
done
printf 'System package removals planned: none. Use your package manager to review any manual removals.\n'
exit "$status"
