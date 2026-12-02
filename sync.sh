#!/usr/bin/env bash
set -euo pipefail
umask 077

usage() { printf 'Usage: bash sync.sh [--dry-run] [--no-pr] [--include-shell-config] [--branch-name NAME]\n'; }
DRY_RUN=false OPEN_PR=true INCLUDE_SHELL_CONFIG=false BRANCH_NAME=''
while (( $# )); do
  case "$1" in
    --dry-run) DRY_RUN=true; shift ;;
    --no-pr) OPEN_PR=false; shift ;;
    --include-shell-config) INCLUDE_SHELL_CONFIG=true; shift ;;
    --branch-name)
      [[ ${2:-} && $2 != -* ]] || { usage >&2; exit 2; }
      BRANCH_NAME=$2
      shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/common.sh"
export GIT_OPTIONAL_LOCKS=0 GIT_TERMINAL_PROMPT=0
cd "$SCRIPT_DIR"

has git || die 'Git is required for sync.'
has cmp || die 'Install diffutils before running sync.'
has rg || die 'Install ripgrep. Sync requires a working secret scan.'
detect_host || die 'A supported native package manager is required to generate the snapshot.'
[[ $(git rev-parse --show-toplevel) == "$SCRIPT_DIR" ]] || die 'Run sync from a full project checkout.'
[[ $SYNC_REMOTE_NAME =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die 'Invalid SYNC_REMOTE_NAME.'
[[ $SYNC_BASE_BRANCH != -* ]] && git check-ref-format "refs/heads/$SYNC_BASE_BRANCH" || die 'Invalid SYNC_BASE_BRANCH.'
branch=${BRANCH_NAME:-sync/$(date -u '+%Y%m%d-%H%M%S')-$$}
[[ $branch != "$SYNC_BASE_BRANCH" && $branch != -* ]] &&
  git check-ref-format "refs/heads/$branch" || die 'Invalid sync branch name.'
git remote get-url "$SYNC_REMOTE_NAME" >/dev/null || die "Configure the $SYNC_REMOTE_NAME remote."
[[ $(git symbolic-ref --quiet --short HEAD) == "$SYNC_BASE_BRANCH" ]] || die "Switch to local $SYNC_BASE_BRANCH first."
dirty=$(git status --porcelain --untracked-files=all)
[[ -z $dirty ]] || die 'Sync requires a clean worktree and index. Review git status.'
require_private_push_target() {
  local url repo visibility
  url=$(git remote get-url --push --all "$SYNC_REMOTE_NAME")
  [[ $url != *$'\n'* ]] || die 'Sync requires exactly one push URL.'
  if [[ $url == /* || $url == file:///* || $url == ./* || $url == ../* ]]; then
    return 0
  fi
  if [[ $url =~ ^(https://github\.com/|git@github\.com:|ssh://git@github\.com/)([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)/?$ ]]; then
    repo=${BASH_REMATCH[2]%.git}
    has gh || die 'Install and authenticate gh to verify a private sync target.'
    visibility=$(gh repo view "$repo" --json visibility --jq .visibility 2>/dev/null) ||
      die "Could not verify the visibility of $repo."
    [[ $visibility == PRIVATE ]] || die 'Git sync cannot publish to a public repository. Use profile export for personal backups.'
  else
    die 'Use a verified private GitHub repository or a local Git remote for sync.'
  fi
}

base=$(git rev-parse HEAD)
if "$DRY_RUN"; then
  note 'Preview uses cached remote state. A live sync will verify it again.'
else
  require_private_push_target
  git fetch --quiet --no-tags "$SYNC_REMOTE_NAME" "+refs/heads/$SYNC_BASE_BRANCH:$REMOTE_REF" ||
    die "Could not fetch $SYNC_REMOTE_NAME/$SYNC_BASE_BRANCH."
fi
remote=$(git rev-parse --verify "$REMOTE_REF" 2>/dev/null) || die "Cached $SYNC_REMOTE_NAME/$SYNC_BASE_BRANCH is unavailable."
if [[ $base != "$remote" ]]; then
  read -r ahead behind < <(git rev-list --left-right --count "$base...$remote")
  die "Local $SYNC_BASE_BRANCH is $ahead ahead and $behind behind $SYNC_REMOTE_NAME/$SYNC_BASE_BRANCH. Reconcile it before sync."
fi

scan() {
  local label=$1 status
  local pattern='-----BEGIN ([A-Z0-9 ]+ )?PRIVATE KEY-----|(^|[^[:alnum:]_])(password|passwd|token|_authToken|authToken|[A-Z0-9_]*(api_?key|secret|token|password))\s*[:=]\s*["\x27]?[[:alnum:]/+=_.-]+|gh[pousr]_[A-Za-z0-9_]+|github_pat_[A-Za-z0-9_]+|(AKIA|ASIA)[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{20,}|sk-(proj-|ant-)?[A-Za-z0-9_-]{16,}|https?://[^/[:space:]]+:[^@/[:space:]]+@'
  # Consume the full input and distinguish a clean scan from a scanner failure.
  if rg --no-config --text --ignore-case --no-filename -e "$pattern" - >/dev/null; then
    die "Secret-like content found in $label. Review the file locally."
  else
    status=$?
    [[ $status == 1 ]] || die "Secret scan failed for $label (exit $status)."
  fi
}

packages=$(snapshot_packages) || die 'Could not generate package snapshot.'
changed=()
if "$INCLUDE_SHELL_CONFIG"; then
  for name in "${SHELL_FILES[@]}"; do
    src="$HOME/$name"
    if [[ -L $src || ! -f $src ]]; then
      note "Skipped $name because it is absent, a symlink, or not a regular file."
    elif ! cmp -s "$src" "dotfiles/$name"; then
      changed+=("dotfiles/$name")
    fi
  done
else
  printf 'Snapshot scope: package inventory only.\n'
fi
if ! cmp -s packages.txt <(printf '%s\n' "$packages"); then changed+=(packages.txt); fi

refresh_stamp() (
  local tmp
  tmp=$(mktemp "$SCRIPT_DIR/.last_sync.local.XXXXXXXX") || exit 1
  trap 'rm -f -- "$tmp"' EXIT
  date +%s > "$tmp" && mv -fT -- "$tmp" "$SCRIPT_DIR/.last_sync.local"
)

if (( ${#changed[@]} == 0 )); then
  printf 'No changes in the snapshot.\n'
  run refresh_stamp
  exit 0
fi

if git show-ref --verify --quiet "refs/heads/$branch"; then die "Local branch $branch already exists."; fi
printf 'Changed: %s\n' "${changed[@]}"

candidate() {
  case "$1" in
    packages.txt) printf '%s\n' "$packages" ;;
    *) cat -- "$HOME/${1##*/}" ;;
  esac
}

if "$DRY_RUN"; then
  for path in "${changed[@]}"; do candidate "$path" | scan "$path"; done
  printf '[dry-run] Commit reviewed paths and push %s to %s.\n' "$branch" "$SYNC_REMOTE_NAME"
  if "$OPEN_PR"; then printf '[dry-run] Attempt to open a PR into %s if GitHub CLI is ready.\n' "$SYNC_BASE_BRANCH"; fi
  exit 0
fi

scratch=$(mktemp -d "${TMPDIR:-/tmp}/wsl-setup-sync.XXXXXXXX")
cleanup() {
  if [[ -e $scratch/candidate/.git ]]; then
    git worktree remove --force "$scratch/candidate" || note "Could not clean temporary checkout: $scratch/candidate"
  fi
  rmdir -- "$scratch" || note "Could not clean temporary directory: $scratch"
}
trap cleanup EXIT
git -c core.hooksPath=/dev/null worktree add --quiet --detach "$scratch/candidate" "$base"
for path in "${changed[@]}"; do
  [[ ! -L $scratch/candidate/$path ]] || die "Refusing to replace symlink: $path"
  candidate "$path" > "$scratch/candidate/$path"
  scan "$path" < "$scratch/candidate/$path"
done
git -C "$scratch/candidate" add -- "${changed[@]}"
# Scan the staged form as well in case Git applies a clean filter.
for path in "${changed[@]}"; do
  git -C "$scratch/candidate" show ":$path" | scan "$path"
done
if git -C "$scratch/candidate" diff --cached --quiet; then
  refresh_stamp
  printf 'No staged snapshot changes.\n'
  exit 0
fi

title="chore: sync environment snapshot ($(date +%F))"
git -C "$scratch/candidate" -c core.hooksPath=/dev/null commit -m "$title"
commit=$(git -C "$scratch/candidate" rev-parse HEAD)
git branch "$branch" "$commit"
ref="refs/heads/$branch"
git push --force-with-lease="$ref:" "$SYNC_REMOTE_NAME" "$ref:$ref" ||
  die "Push failed. Snapshot commit is on local branch $branch."
refresh_stamp
printf 'Pushed %s.\n' "$branch"

if "$OPEN_PR" && has gh; then
  url=$(git remote get-url --push "$SYNC_REMOTE_NAME")
  if [[ $url =~ ^(https://|git@|ssh://git@)([^/:]+)[/:]([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)/?$ ]]; then
    host=${BASH_REMATCH[2]} owner=${BASH_REMATCH[3]} repo=${BASH_REMATCH[4]%.git}
    if gh auth status --hostname "$host" >/dev/null 2>&1; then
      gh pr create --repo "$host/$owner/$repo" --base "$SYNC_BASE_BRANCH" --head "$branch" --title "$title" \
        --body 'Review the selected environment snapshot files before merging.' ||
        die "Branch $branch was pushed. PR creation failed."
      exit 0
    fi
  fi
fi
if "$OPEN_PR"; then note 'Branch pushed. Open a PR manually if GitHub CLI is unavailable or unauthenticated.'; fi
