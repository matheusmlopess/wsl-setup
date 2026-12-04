#!/usr/bin/env bash
set -euo pipefail

DRY_RUN=false SHELL_SMOKE=false
usage() { printf 'Usage: bash check.sh [--dry-run | --shell-smoke]\n'; }
case "${1:-}" in
  '') ;;
  --dry-run) DRY_RUN=true ;;
  --shell-smoke) SHELL_SMOKE=true ;;
  -h|--help) usage; exit 0 ;;
  *) usage >&2; exit 2 ;;
esac
if (( $# > 1 )); then usage >&2; exit 2; fi
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/common.sh"
issues=0
if ! detect_host; then
  note '[MISS] Supported Linux package manager unavailable.'
  issues=$((issues + 1))
fi
show_host

printf '\nSystem packages\n'
while IFS= read -r line || [[ $line ]]; do
  read_package "$line" || continue
  if [[ $PKG == - ]]; then
    printf '[SKIP] %s has no standalone package mapping\n' "$FEATURE"
  elif package_installed "$PKG"; then
    printf '[OK] %s\n' "$PKG"
  elif runtime_on_path "$PKG"; then
    printf '[INFO] %s runtime supplied on PATH\n' "$FEATURE"
  elif [[ $TIER == required ]]; then
    note "[MISS] $PKG"
    issues=$((issues + 1))
  else
    printf '[OPTIONAL] %s missing or unavailable from configured repositories\n' "$PKG"
  fi
done < <(manifest_lines packages-desired.txt)

printf '\nCLI tools and shell configuration\n'
source "$SCRIPT_DIR/lib/health.sh"
probe_home=-
if ! "$DRY_RUN"; then
  has timeout || die 'Install the coreutils timeout command to run health probes.'
  probe_home=$(mktemp -d "${TMPDIR:-/tmp}/wsl-setup-check.XXXXXXXX")
  trap 'rm -rf -- "$probe_home"' EXIT
fi
check_commands "$probe_home" "$SCRIPT_DIR" || issues=$((issues + 1))

if "$SHELL_SMOKE"; then
  for shell in bash zsh; do
    printf '\nFresh interactive %s\n' "$shell"
    shell_path=$(type -P "$shell") || continue
    # Discard startup output, which can contain private information. Only the
    # probe subprocess writes to the report.
    report="$probe_home/$shell.report"
    if timeout -k 2s 90s env -i HOME="$HOME" USER="$(id -un)" LOGNAME="$(id -un)" \
      PATH=/usr/local/bin:/usr/bin:/bin TERM=dumb SHELL="$shell_path" \
      "$shell_path" -ic 'exec bash "$1" "$2" "$3" > "$4"' wsl-setup \
      "$SCRIPT_DIR/lib/health.sh" "$probe_home" "$SCRIPT_DIR" "$report" >/dev/null 2>&1; then
      if [[ ! -s $report ]]; then
        note "[REQUIRED] $shell exited before running its probes."
        issues=$((issues + 1))
      fi
    else
      note "[REQUIRED] $shell startup or required command probes failed."
      issues=$((issues + 1))
    fi
    if [[ -s $report ]]; then cat -- "$report"; fi
  done
fi
if ! "$DRY_RUN" && has gh; then
  if timeout -k 2s 10s gh auth status >/dev/null 2>&1; then
    printf '[OK] GitHub CLI authentication is valid\n'
  else
    printf '[INFO] GitHub CLI authentication unavailable. Check gh auth status in your terminal.\n'
  fi
fi
for name in "${MANAGED_FILES[@]}"; do
  if [[ -f $HOME/$name ]]; then
    printf '[OK] %s present\n' "$name"
    if [[ -f $STATE_DIR/files/$name/installed && $(file_digest "$HOME/$name") != "$(cat "$STATE_DIR/files/$name/installed")" ]]; then
      printf '[INFO] %s differs from the version setup installed\n' "$name"
    fi
  else
    printf '[INFO] %s absent\n' "$name"
  fi
done
printf 'Login shell: %s\n' "$(default_shell || printf unknown)"
if has git; then
  for key in user.name user.email; do
    if [[ -n $(git config --global --get "$key" 2>/dev/null) ]]; then
      printf '[OK] Git %s configured\n' "$key"
    else
      printf '[INFO] Git %s is unset\n' "$key"
    fi
  done
fi

printf '\nSnapshot and repository status\n'
if [[ $MANAGER != unknown && $(snapshot_packages) == "$(cat "$SCRIPT_DIR/packages.txt" 2>/dev/null)" ]]; then
  printf '[OK] Package snapshot matches\n'
else
  printf '[INFO] Package snapshot differs or is unavailable\n'
fi
for name in "${SHELL_FILES[@]}"; do
  if [[ -f $HOME/$name ]] && ! cmp -s "$HOME/$name" "$SCRIPT_DIR/dotfiles/$name"; then
    printf '[INFO] %s differs from the tracked snapshot\n' "$name"
  fi
done
if has git && git -C "$SCRIPT_DIR" show-ref --verify --quiet "$REMOTE_REF" 2>/dev/null; then
  counts=$(git -C "$SCRIPT_DIR" rev-list --left-right --count "HEAD...$REMOTE_REF")
  read -r ahead behind <<< "$counts"
  printf 'Against cached %s/%s: %s ahead, %s behind\n' "$SYNC_REMOTE_NAME" "$SYNC_BASE_BRANCH" "$ahead" "$behind"
else
  printf '[INFO] Cached remote branch is unavailable\n'
fi
printf '\nRequired issues: %s\n' "$issues"
(( issues == 0 ))
