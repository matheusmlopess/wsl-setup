# Shared by the four lifecycle entry points.
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
note() { printf '%s\n' "$*" >&2; }
has() { command -v "$1" >/dev/null 2>&1; }
run() {
  if "$DRY_RUN"; then
    printf '[dry-run]'
    printf ' %q' "$@"
    printf '\n'
  else
    "$@"
  fi
}

detect_host() {
  DISTRO=unknown VERSION=unknown FAMILY=unknown MANAGER=unknown
  local ID='' ID_LIKE='' VERSION_ID='' candidate os_release=${1:-/etc/os-release}
  if [[ -r $os_release ]]; then
    . "$os_release"
    DISTRO=${ID:-unknown}
    VERSION=${VERSION_ID:-rolling}
  fi
  ARCH=$(uname -m)
  PLATFORM=Linux INIT=unknown
  [[ $(uname -s) == Linux ]] || return 1
  if [[ ! -e /.dockerenv && ! -e /run/.containerenv ]] &&
    [[ ${WSL_DISTRO_NAME:-} || $(uname -r) == *[Mm]icrosoft* ]]; then
    PLATFORM=WSL
  fi
  INIT=$(cat /proc/1/comm 2>/dev/null || printf unknown)
  for candidate in $ID $ID_LIKE fallback; do
    case "$candidate" in
      debian|ubuntu) FAMILY=apt ;;
      fedora|rhel|centos|rocky|almalinux) FAMILY=dnf ;;
      arch|manjaro) FAMILY=pacman ;;
      suse|opensuse*) FAMILY=zypper ;;
      fallback)
        if has apt-get; then MANAGER=apt
        elif has dnf || has dnf5; then MANAGER=dnf
        elif has pacman; then MANAGER=pacman
        elif has zypper; then MANAGER=zypper
        fi
        if [[ $MANAGER != unknown ]] && package_query_available; then return 0; fi
        MANAGER=unknown
        return 1
        ;;
      *) continue ;;
    esac
    case "$FAMILY" in
      apt) has apt-get || return 1 ;;
      dnf) has dnf || has dnf5 || return 1 ;;
      pacman|zypper) has "$FAMILY" || return 1 ;;
    esac
    MANAGER=$FAMILY
    if package_query_available; then return 0; fi
    MANAGER=unknown
    return 1
  done
  return 1
}

show_host() { printf '%s %s (%s, %s, init=%s, packages=%s)\n' "$DISTRO" "$VERSION" "$PLATFORM" "$ARCH" "$INIT" "$MANAGER"; }

package_query_available() {
  case "$MANAGER" in
    apt) has dpkg-query ;;
    dnf|zypper) has rpm ;;
    pacman) has pacman ;;
    *) return 1 ;;
  esac
}

package_installed() {
  case "$MANAGER" in
    apt) [[ $(dpkg-query -W -f='${Status}' -- "$1" 2>/dev/null) == 'install ok installed' ]] ;;
    dnf) rpm -q -- "$1" >/dev/null 2>&1 ;;
    # openSUSE uses capabilities for packages such as its default python3.
    zypper) rpm -q -- "$1" >/dev/null 2>&1 || rpm -q --whatprovides -- "$1" >/dev/null 2>&1 ;;
    pacman) pacman -Q -- "$1" >/dev/null 2>&1 ;;
    *) return 1 ;;
  esac
}

runtime_on_path() {
  case "$1" in
    nodejs) has node ;;
    npm) has npm ;;
    *) return 1 ;;
  esac
}

package_install_command() {
  case "$MANAGER" in
    apt) INSTALL=(apt-get install -y --) ;;
    dnf)
      if has dnf; then INSTALL=(dnf install -y --); else INSTALL=(dnf5 install -y --); fi ;;
    pacman) INSTALL=(pacman -S --needed --noconfirm --) ;;
    zypper) INSTALL=(zypper --non-interactive install --) ;;
  esac
}

# Populates TIER, FEATURE, and PKG using the same contract in setup, check and sync.
read_package() {
  local apt dnf pacman zypper extra
  read -r TIER FEATURE apt dnf pacman zypper extra <<< "$1"
  [[ $TIER && $TIER != \#* ]] || return 1
  case "$MANAGER" in
    apt) PKG=$apt ;; dnf) PKG=$dnf ;; pacman) PKG=$pacman ;; zypper) PKG=$zypper ;;
    *) PKG=- ;;
  esac
}

# Private per-environment additions written by `wsl-setup env apply`. They stay out
# of this public checkout and out of sync.sh, which publishes the base lists only.
INVENTORY_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/wsl-setup/inventory"

# Prints a base manifest followed by the environment overlay, first entry wins.
# Pure Bash: minimal images (e.g. openSUSE) may not have awk before setup installs it.
manifest_lines() {
  local overlay="$INVENTORY_DIR/$1" line key
  local -A seen=()
  local -a fields
  while IFS= read -r line || [[ $line ]]; do
    [[ $line =~ ^[[:space:]]*(#|$) ]] && continue
    read -ra fields <<< "$line"
    if (( ${#fields[@]} >= 3 )); then key=${fields[1]}; else key=${fields[0]}; fi
    key=${key%%:*}
    [[ -n ${seen[$key]+x} ]] && continue
    seen[$key]=1
    printf '%s\n' "$line"
  done < <(cat -- "$SCRIPT_DIR/$1"; if [[ -f $overlay && ! -L $overlay ]]; then printf '\n'; cat -- "$overlay"; fi)
}

tool_entries() {
  local entry rest
  while read -r entry rest || [[ $entry ]]; do
    if [[ $entry && $entry != \#* ]]; then printf '%s\n' "$entry"; fi
  done < "$1"
}

STATE_DIR="$HOME/.local/share/wsl-setup"
TOOL_PREFIX="$STATE_DIR/tools"
export PATH="$HOME/.local/bin:$TOOL_PREFIX/bin:$PATH"
export PIPX_HOME="$TOOL_PREFIX/pipx" PIPX_BIN_DIR="$TOOL_PREFIX/bin"
SYNC_REMOTE_NAME=${SYNC_REMOTE_NAME:-origin}
if [[ -z ${SYNC_BASE_BRANCH:-} ]] && has git; then
  remote_head=$(git -C "$SCRIPT_DIR" symbolic-ref --short "refs/remotes/$SYNC_REMOTE_NAME/HEAD" 2>/dev/null || true)
  SYNC_BASE_BRANCH=${remote_head#"$SYNC_REMOTE_NAME"/}
  if [[ -z $SYNC_BASE_BRANCH ]] && git -C "$SCRIPT_DIR" show-ref --verify --quiet refs/heads/main 2>/dev/null; then
    SYNC_BASE_BRANCH=main
  fi
fi
SYNC_BASE_BRANCH=${SYNC_BASE_BRANCH:-master}
REMOTE_REF="refs/remotes/$SYNC_REMOTE_NAME/$SYNC_BASE_BRANCH"
SHELL_FILES=(.bashrc .zshrc)
MANAGED_FILES=(.bashrc .zshrc .gitconfig .npmrc)

snapshot_packages() {
  local line file entry cmd
  printf '# Installed project packages and available CLI tools\n'
  printf '[system:%s]\n' "$MANAGER"
  while IFS= read -r line || [[ $line ]]; do
    read_package "$line" || continue
    if [[ $PKG != - ]] && package_installed "$PKG"; then printf '%s\n' "$PKG"; fi
  done < "$SCRIPT_DIR/packages-desired.txt" | LC_ALL=C sort -u
  for file in npm-globals python-globals; do
    printf '[%s]\n' "$file"
    while IFS= read -r entry; do
      cmd=${entry##*:}
      if has "$cmd"; then printf '%s\n' "${entry%%:*}"; fi
    done < <(tool_entries "$SCRIPT_DIR/$file.txt") | LC_ALL=C sort -u
  done
}

file_digest() {
  local digest
  digest=$(sha256sum < "$1") || return
  printf '%s\n' "${digest%% *}"
}

replace_file() (
  local src=$1 dst=$2 tmp
  tmp=$(mktemp "${dst}.wsl-setup.XXXXXXXX") || exit 1
  trap 'rm -f -- "$tmp"' EXIT
  cp -p -- "$src" "$tmp" && mv -fT -- "$tmp" "$dst"
)

default_shell() { getent passwd "$(id -un)" | cut -d: -f7; }

lock_state() {
  if ! "$DRY_RUN"; then
    has flock || die 'flock is required to coordinate setup and teardown.'
    mkdir -p -- "$STATE_DIR"
    exec 9>"$STATE_DIR/lock"
    flock -n 9 || die 'Setup or teardown is already running.'
  fi
}
