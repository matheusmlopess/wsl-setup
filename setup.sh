#!/usr/bin/env bash
set -euo pipefail
umask 077

usage() { printf 'Usage: bash setup.sh [--dry-run] [--replace-shell-config] [--set-shell]\n'; }
DRY_RUN=false REPLACE_SHELL=false SET_SHELL=false
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=true ;;
    --replace-shell-config) REPLACE_SHELL=true ;;
    --set-shell) SET_SHELL=true ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/common.sh"
detect_host || die 'Supported Linux package managers are apt, dnf, pacman and zypper. Install the native manager or provision tools manually.'
show_host
(( EUID != 0 )) || "$DRY_RUN" || die 'Run setup as the target user. It uses sudo for system packages only.'

for file in packages-desired.txt npm-globals.txt python-globals.txt dotfiles/.bashrc dotfiles/.zshrc dotfiles/.gitconfig.template dotfiles/.npmrc.template; do
  [[ -r $SCRIPT_DIR/$file ]] || die "Missing input: $file"
done

runtime_ready() {
  local cmd
  runtime_on_path "$1" || return 1
  "$DRY_RUN" && return 0
  case "$1" in
    nodejs) cmd=node ;;
    npm) cmd=npm ;;
  esac
  timeout -k 2s 10s "$cmd" --version >/dev/null 2>&1
}

required=() optional=()
while IFS= read -r line || [[ $line ]]; do
  read_package "$line" || continue
  if [[ $PKG == - ]]; then
    note "No standalone $FEATURE package mapped for $MANAGER."
  elif ! package_installed "$PKG" && ! runtime_ready "$PKG"; then
    if [[ $TIER == required ]]; then required+=("$PKG"); else optional+=("$PKG"); fi
  fi
done < <(manifest_lines packages-desired.txt)

lock_state
package_install_command
admin=()
if (( EUID != 0 && ${#required[@]} + ${#optional[@]} )); then
  has sudo || "$DRY_RUN" || die 'Install sudo or have an administrator install the manifest packages first.'
  admin=(sudo)
fi
if (( ${#required[@]} + ${#optional[@]} )) && [[ $MANAGER == apt ]]; then
  run "${admin[@]}" apt-get update
fi
if (( ${#required[@]} )); then
  run "${admin[@]}" "${INSTALL[@]}" "${required[@]}"
  if ! "$DRY_RUN"; then
    for pkg in "${required[@]}"; do
      package_installed "$pkg" || die "Required package did not register as installed: $pkg"
    done
  fi
fi
for pkg in "${optional[@]}"; do
  if "$DRY_RUN" || { ! package_installed "$pkg" && ! runtime_ready "$pkg"; }; then
    run "${admin[@]}" "${INSTALL[@]}" "$pkg" || note "Optional package $pkg failed. Check the package manager output and configured repositories."
  fi
done

# Existing files are preserved unless the caller asks to replace a shell file.
configure_file() (
  local name=$1 template=$2 dst="$HOME/$1" record source_file baseline=absent installed
  record="$STATE_DIR/files/$name"
  if [[ -L $dst || ( -e $dst && ! -f $dst ) ]]; then
    note "Preserved $dst (symlink or non-regular file)."
    return
  fi
  if [[ -d $record ]]; then
    if [[ -f $dst && $(file_digest "$dst") == "$(cat "$record/installed")" ]]; then
      printf 'Already configured %s\n' "$name"
    elif [[ -f $dst && -f $record/original ]] && cmp -s "$dst" "$record/original"; then
      run replace_file "$record/configured" "$dst"
    elif [[ ! -e $dst && ! -f $record/original ]]; then
      run replace_file "$record/configured" "$dst"
    else
      note "Preserved local changes to $dst."
    fi
    return
  fi
  if [[ -f $dst && $name != .bashrc && $name != .zshrc ]]; then
    printf 'Preserved existing %s\n' "$name"
    return
  fi
  if "$DRY_RUN"; then
    printf '[dry-run] Configure %s and retain a backup if it exists\n' "$dst"
    return
  fi
  mkdir -p -- "$STATE_DIR/files"
  source_file=$(mktemp -d "$STATE_DIR/files/.record.XXXXXXXX")
  trap 'if [[ -d $source_file ]]; then rm -f -- "$source_file/configured" "$source_file/original" "$source_file/installed"; rmdir -- "$source_file"; fi' EXIT
  if [[ -f $dst ]]; then
    cp -p -- "$dst" "$source_file/original"
    baseline=$(file_digest "$source_file/original")
  fi
  if [[ -f $dst ]] && ! "$REPLACE_SHELL"; then
    cat "$source_file/original" > "$source_file/configured"
  else
    cat "$template" > "$source_file/configured"
  fi
  if [[ $name == .bashrc || $name == .zshrc ]] &&
    ! grep -Fxq '# Paths for tools installed by WSL Setup' "$source_file/configured"; then
    cat >> "$source_file/configured" <<'BLOCK'

# Paths for tools installed by WSL Setup
export PATH="$HOME/.local/bin:$HOME/.local/share/wsl-setup/tools/bin:$PATH"
BLOCK
  fi
  installed=$(file_digest "$source_file/configured")
  printf '%s\n' "$installed" > "$source_file/installed"
  if [[ $baseline != absent ]]; then
    cmp -s "$dst" "$source_file/original" || die "File changed during setup: $dst"
  else
    [[ ! -e $dst && ! -L $dst ]] || die "File appeared during setup: $dst"
  fi
  mv -T -- "$source_file" "$record"
  replace_file "$record/configured" "$dst"
  printf 'Configured %s\n' "$name"
)

configure_file .bashrc "$SCRIPT_DIR/dotfiles/.bashrc"
configure_file .zshrc "$SCRIPT_DIR/dotfiles/.zshrc"
configure_file .gitconfig "$SCRIPT_DIR/dotfiles/.gitconfig.template"
configure_file .npmrc "$SCRIPT_DIR/dotfiles/.npmrc.template"

install_cli_tools() {
  local manifest=$1 manager=$2 entry pkg cmd
  shift 2
  while IFS= read -r entry; do
    pkg=${entry%%:*}
    cmd=${entry##*:}
    if has "$cmd"; then
      printf 'Available: %s\n' "$cmd"
    elif "$DRY_RUN" || has "$manager"; then
      if ! run "$manager" "$@" "$pkg"; then
        note "Optional tool $pkg failed. See the $manager error above."
        if [[ $manager == npm ]]; then
          note "Runtime: Node $(node --version 2>/dev/null || printf unavailable), npm $(npm --version 2>/dev/null || printf unavailable)."
        fi
      fi
      if ! "$DRY_RUN" && ! has "$cmd"; then note "$cmd is still unavailable."; fi
    else
      note "Skipped $pkg: $manager is unavailable."
    fi
  done < <(tool_entries "$manifest")
}
install_cli_tools <(manifest_lines npm-globals.txt) npm install --global --engine-strict --prefix "$TOOL_PREFIX"
install_cli_tools <(manifest_lines python-globals.txt) pipx install

if "$SET_SHELL"; then
  if "$DRY_RUN"; then
    printf '[dry-run] Set the login shell to zsh and record the previous shell\n'
  else
    current=$(default_shell)
    target=$(command -v zsh) || die 'zsh is unavailable.'
    [[ $current == /* ]] || die 'Could not determine the previous login shell.'
    if [[ $current != "$target" ]]; then
      has chsh || die 'chsh is unavailable. Change the shell manually.'
      if [[ ! -f $STATE_DIR/shell ]]; then
        printf '%s\n%s\n' "$current" "$target" > "$STATE_DIR/shell"
      fi
      chsh -s "$target"
    fi
  fi
fi

printf 'Run bash check.sh to inspect the result.\n'
has claude || note 'Claude CLI is optional. Install it separately with your preferred provider.'
note 'GitHub login and Git identity can be configured separately.'
