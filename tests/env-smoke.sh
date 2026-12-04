#!/usr/bin/env bash
# Two fake machines (personal, enterprise) exchange environments through a fixture
# profile checkout. Covers export, diff, append merges, conflicts, idempotency,
# boundary rules, the package overlay and the legacy single-profile file.
set -euo pipefail
project=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
unset XDG_CONFIG_HOME
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
repo="$fixture/profile-repo"
mkdir -p "$repo" && git -C "$repo" init -q
p="$fixture/personal" e="$fixture/enterprise"
mkdir -p "$p/.claude/projects/-home-u-repo-personal-money/memory" "$p/.claude/projects/-home-u-repo-tools/memory" \
         "$e/.claude/projects/-home-u-repo-corp/memory" "$e/.config/wsl-setup/inventory"
printf 'export EDITOR=vim\nalias ll="ls -l"\n' > "$p/.bashrc"
printf '[user]\n\tname = Me\n' > "$p/.gitconfig"
printf '{"theme": "dark", "permissions": {"allow": ["Bash(ls)"]}}\n' > "$p/.claude/settings.json"
printf 'balance notes\n' > "$p/.claude/projects/-home-u-repo-personal-money/memory/money.md"
printf 'tools note\n' > "$p/.claude/projects/-home-u-repo-tools/memory/tools.md"
printf 'export EDITOR=nano\nalias ll="ls -l"\nexport HTTPS_PROXY=http://proxy.corp:8080\ncorp_fn() {\n  echo corp\n}\n' > "$e/.bashrc"
printf '[user]\n\tname = Me\n\temail = me@corp.example\n' > "$e/.gitconfig"
printf '{"theme": "light", "permissions": {"allow": ["Bash(kubectl get:*)"]}, "model": "opus"}\n' > "$e/.claude/settings.json"
printf 'corp memory\n' > "$e/.claude/projects/-home-u-repo-corp/memory/corp.md"
printf 'corp-cli:corp\n' > "$e/.config/wsl-setup/inventory/npm-globals.txt"
mkdir -p "$p/.config/wsl-setup/inventory" && printf 'home-cli:home\n' > "$p/.config/wsl-setup/inventory/npm-globals.txt"
printf 'export PATH="$HOME/bin:$PATH"\n' >> "$p/.bashrc"

ws() { HOME=$1 python3 -B "$project/lib/env.py" "${@:2}"; }
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

ws "$p" init personal --repo-dir "$repo" >/dev/null
ws "$e" init enterprise --repo-dir "$repo" >/dev/null
for name in personal enterprise aggregated; do ws "$p" keygen "$name" >/dev/null; done
mkdir -p "$e/.local/state/wsl-setup/keys"
cp -p "$p/.local/state/wsl-setup/keys/enterprise.key" "$e/.local/state/wsl-setup/keys/"

# Exports preview first and write only with --apply.
ws "$p" export personal | grep -q 'Add --apply' || fail 'export did not preview'
[[ ! -e $repo/envs/personal ]] || fail 'preview wrote an archive'
ws "$p" export personal --apply >/dev/null
# A machine cannot replace another environment by exporting under its name.
if ws "$p" export enterprise 2>"$fixture/err"; then fail 'export under another name was allowed'; fi
grep -q 'env merge @local --into enterprise' "$fixture/err" || fail 'guard message'
ws "$e" export enterprise --apply >/dev/null
[[ -f $repo/envs/personal/profile.tar.gpg && -f $repo/envs/enterprise/profile.tar.gpg ]] || fail 'archives missing'
ws "$p" list | grep -q '^enterprise .*key present' || fail 'list'

# Diff prints paths and package names, never contents.
out=$(ws "$p" diff enterprise personal)
grep -q 'Only in enterprise: .claude/projects/-home-u-repo-corp/memory/corp.md' <<< "$out" || fail 'diff missing path'
grep -q 'Only in enterprise: npm-globals.txt corp-cli' <<< "$out" || fail 'diff missing tool'
! grep -q 'proxy.corp' <<< "$out" || fail 'diff leaked content'
ws "$p" diff personal @local | grep -q '0 only in personal, 0 only in @local, 0 differ' || fail 'local diff'

# Aggregated = union, minus personal/ memory.
out=$(ws "$p" merge enterprise personal --into aggregated)
grep -q 'Preview only' <<< "$out" || fail 'merge did not preview'
grep -q 'Skip    .claude/projects/-home-u-repo-personal-money' <<< "$out" || fail 'personal memory not skipped'
grep -q 'Conflict .claude/settings.json  (personal): .theme' <<< "$out" || fail 'json conflict not listed'
grep -q 'Conflict .bashrc  (personal): variable EDITOR is set differently' <<< "$out" || fail 'setting conflict not listed'
[[ $(grep -c '^Conflict' <<< "$out") == 2 ]] || fail "unexpected conflicts: $out"
! grep -q 'vim\|nano' <<< "$out" || fail 'conflict leaked a value'
ws "$p" merge enterprise personal --into aggregated --apply >/dev/null
out=$(ws "$p" diff aggregated personal)
grep -q 'Only in personal: .claude/projects/-home-u-repo-personal-money/memory/money.md' <<< "$out" || fail 'aggregated holds personal memory'
grep -q 'Only in aggregated: .claude/projects/-home-u-repo-corp/memory/corp.md' <<< "$out" || fail 'aggregated lacks enterprise memory'
again=$(ws "$p" merge enterprise personal --into aggregated)
grep -q 'Update aggregated: 0 new, 0 appended' <<< "$again" || fail "merge not idempotent: $again"

# Port enterprise onto the personal machine: append, keep local values, block corp memory.
ws "$p" apply enterprise --apply >/dev/null
grep -q '^export HTTPS_PROXY=http://proxy.corp:8080$' "$p/.bashrc" || fail 'missing appended line'
grep -q '^export EDITOR=vim$' "$p/.bashrc" && ! grep -q 'EDITOR=nano' "$p/.bashrc" || fail 'conflicting value was appended'
grep -qx 'home-cli:home' "$p/.config/wsl-setup/inventory/npm-globals.txt" || fail 'local overlay lost'
grep -q '^# >>> wsl-setup merge: from enterprise >>>$' "$p/.bashrc" || fail 'missing block marker'
grep -q '^corp_fn() {$' "$p/.bashrc" && grep -q '^}$' "$p/.bashrc" || fail 'function hunk split'
bash -n "$p/.bashrc" || fail 'merged bashrc is not valid shell'
[[ $(grep -c 'alias ll' "$p/.bashrc") == 1 ]] || fail 'duplicated existing line'
grep -A3 'from enterprise' "$p/.gitconfig" | grep -q '^\[user\]$' || fail 'gitconfig hunk lost its section'
python3 - "$p/.claude/settings.json" <<'PY' || fail 'settings merge'
import json, sys
s = json.load(open(sys.argv[1]))
assert s["theme"] == "dark" and s["model"] == "opus", s
assert s["permissions"]["allow"] == ["Bash(ls)", "Bash(kubectl get:*)"], s
PY
[[ ! -e $p/.claude/projects/-home-u-repo-corp ]] || fail 'enterprise memory entered personal'
grep -qx 'corp-cli:corp' "$p/.config/wsl-setup/inventory/npm-globals.txt" || fail 'overlay not written'
ws "$p" apply enterprise | grep -q '0 new, 0 appended' || fail 'apply not idempotent'
cp "$p/.bashrc" "$fixture/before"
ws "$p" apply enterprise --apply >/dev/null
cmp -s "$p/.bashrc" "$fixture/before" || fail 'second apply changed bashrc'

# The overlay reaches setup/check through manifest_lines, base entries first.
out=$(HOME="$p" SCRIPT_DIR="$project" bash -c 'source "$SCRIPT_DIR/lib/common.sh"; manifest_lines npm-globals.txt')
grep -qx 'corp-cli:corp' <<< "$out" || fail 'manifest_lines ignored overlay'
grep -qx '@openai/codex:codex' <<< "$out" || fail 'manifest_lines lost base entry'

# Legacy: a root profile.tar.gpg from `profile export` is read as enterprise.
legacy="$fixture/legacy" && mkdir -p "$legacy" && git -C "$legacy" init -q
mkdir -p "$fixture/old/.local/state/wsl-setup" && chmod 700 "$fixture/old/.local" "$fixture/old/.local/state" "$fixture/old/.local/state/wsl-setup"
printf 'export OLD=1\n' > "$fixture/old/.bashrc"
HOME="$fixture/old" python3 -B "$project/lib/profile.py" keygen >/dev/null
HOME="$fixture/old" python3 -B "$project/lib/snapshot.py" save >/dev/null
HOME="$fixture/old" python3 -B "$project/lib/profile.py" export "$legacy/profile.tar.gpg" >/dev/null
ws "$fixture/old" init enterprise --repo-dir "$legacy" >/dev/null
ws "$fixture/old" list | grep -q 'legacy root file' || fail 'legacy not listed'
ws "$fixture/old" diff enterprise @local | grep -q '0 differ' || fail 'legacy archive unreadable'

printf 'PASS: env export/diff/merge/apply, boundaries, idempotent appends, overlay and legacy profile.\n'
