#!/usr/bin/env bash
set -euo pipefail

project=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
mkdir -p "$fixture/checkout" "$fixture/user"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export SYNC_REMOTE_NAME=origin SYNC_BASE_BRANCH=master
git init --bare -q "$fixture/remote.git"
cd "$fixture/checkout"
cp -r "$project"/{sync.sh,lib,dotfiles,packages.txt,packages-desired.txt,npm-globals.txt,python-globals.txt,.gitignore} .
git init -qb master
git config user.name 'Smoke Fixture'
git config user.email 'smoke@example.invalid'
printf 'fixture baseline\n' > packages.txt
git add .
git commit -qm baseline
git remote add origin "$fixture/remote.git"
git push -q origin master

sync() { env HOME="$fixture/user" bash ./sync.sh --no-pr "$@"; }
printf 'export API_KEY=fixtureSecretValue\n' > "$fixture/user/.bashrc"
sync --dry-run > "$fixture/default.preview"
[[ ! -e .last_sync.local ]]
if grep -Fq 'dotfiles/.bashrc' "$fixture/default.preview"; then exit 1; fi
sync --branch-name sync/packages
[[ $(git diff --name-only master sync/packages) == packages.txt ]]

assert_blocked() {
  if sync --include-shell-config --branch-name sync/blocked "$@" >"$fixture/blocked.log" 2>&1; then
    printf 'Expected secret scan to block sync\n' >&2
    exit 1
  fi
  grep -Fq 'Secret-like content' "$fixture/blocked.log"
  if grep -Fq 'fixtureSecretValue' "$fixture/blocked.log"; then exit 1; fi
}
assert_blocked --dry-run
assert_blocked
if git show-ref --verify --quiet refs/heads/sync/blocked; then exit 1; fi
if git --git-dir="$fixture/remote.git" show-ref --verify --quiet refs/heads/sync/blocked; then exit 1; fi

printf '# portable Bash fixture\n' > "$fixture/user/.bashrc"
sync --dry-run --include-shell-config > "$fixture/opt-in.preview"
grep -Fxq 'Changed: dotfiles/.bashrc' "$fixture/opt-in.preview"
sync --include-shell-config --branch-name sync/with-shell
git show sync/with-shell:dotfiles/.bashrc | cmp - "$fixture/user/.bashrc"
[[ $(git branch --show-current) == master && -z $(git status --porcelain) ]]
printf 'Default scope, explicit shell opt-in, and secret rejection passed.\n'
