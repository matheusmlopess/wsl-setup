# 7. Package overlay, sync, and the automated tests

<!-- version: 1.0.0 -->
Concept: [E. Package overlay](appendix/E-package-overlay.md) ·
[F. Snapshots vs profiles vs sync](appendix/F-snapshots-profiles-sync.md).
[Index](README.md) · previous: [6. Apply](06-apply-and-port.md) · next: [8. Token switcher](08-token-switcher.md)

## 7.1 Setup installs what the overlay adds

After 6.2 the personal overlay contains `corp-cli`:

```bash
as_p setup --dry-run 2>&1 | grep -E 'corp|gemini'
```

Example:

```text
Available: gemini
[dry-run] npm install --global --engine-strict --prefix ~/uat-wsl/personal/.local/share/wsl-setup/tools corp-cli
```

**Check:** `gemini` is found; `corp-cli` would be installed into the wsl-setup tool folder. Don't run the real
`setup` now: `corp-cli` is a made-up package name and npm would fail (setup reports it as an optional failure and
carries on).

## 7.2 How the lists are combined

`manifest_lines` prints the public base list followed by the overlay, with comments removed and the first entry for
each package kept:

```bash
R=~/repo/tooling/wsl-setup   # set before HOME changes, or ~ points into the fake machine
HOME=$p SCRIPT_DIR=$R bash -c 'source "$SCRIPT_DIR/lib/common.sh"; manifest_lines npm-globals.txt'
```

Example:

```text
@mermaid-js/mermaid-cli:mmdc
@openai/codex:codex
@google/gemini-cli:gemini
corp-cli:corp
```

**Check:** the two base tools first, then the overlay tools, no block markers, no duplicates. Add
`@openai/codex:codex` to the overlay and run it again: still one `codex` line (base wins).

## 7.3 Check reports overlay tools

```bash
as_p check 2>&1 | grep -E 'gemini|corp'
```

Example:

```text
[OK] gemini starts
[OPTIONAL] corp missing from PATH
```

**Check:** overlay tools are probed like base tools; a missing one is `OPTIONAL`, not a required issue.

## 7.4 Sync never publishes the overlay

`sync` publishes the package inventory to the **public** wsl-setup repo. The overlay must never go there.

```bash
grep -n 'manifest_lines\|INVENTORY_DIR\|wsl-setup/inventory' ~/repo/tooling/wsl-setup/sync.sh; echo "grep exit: $?"
sed -n '/^snapshot_packages()/,/^}/p' ~/repo/tooling/wsl-setup/lib/common.sh
as_p sync --dry-run; echo "exit=$?"
```

Example:

```text
grep exit: 1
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
Error: Sync requires a clean worktree and index. Review git status.
exit=1
```

**Check:**
- `sync.sh` never mentions the overlay (`grep exit: 1` = nothing found); the inventory it publishes comes from
  `snapshot_packages`, which reads only `$SCRIPT_DIR/…` (the public checkout), never `manifest_lines`;
- `sync` refuses to run while the checkout has uncommitted changes (finding F-9). After you commit the `env` work, run
  `as_p sync --dry-run` again: the preview must not contain `gemini` or `corp-cli`.

## 7.5 The automated tests

```bash
cd ~/repo/tooling/wsl-setup
bash tests/env-smoke.sh
bash tests/sync-smoke.sh 2>&1 | tail -1
cd - >/dev/null
```

Example:

```text
PASS: env export/diff/merge/apply, boundaries, idempotent appends, overlay and legacy profile.
Default scope, explicit shell opt-in, and secret rejection passed.
```

**Check:** both pass. `env-smoke` runs two fixture machines through what files 4–6 did by hand, plus the
legacy-file path. Both tests use temporary folders and a local fixture remote; the `Pushed sync/...` lines from
`sync-smoke` go to that fixture, never to GitHub. CI runs both on every push (`.github/workflows/smoke.yml`, jobs
`sync` and `environments`).
