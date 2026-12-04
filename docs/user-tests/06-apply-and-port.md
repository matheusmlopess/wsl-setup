# 6. Apply: bring an environment onto a machine

<!-- version: 1.0.0 -->
`env apply NAME` compares NAME with this machine and writes the difference into your real files (here: the fake
personal HOME). `--mode append` (default) never deletes; `--mode replace` overwrites like the old `profile restore`.
Both preview unless `--apply`, and both save a snapshot before writing.
Concepts: [C. Merge rules](appendix/C-merge-rules.md) · [D. Boundaries](appendix/D-boundaries-and-origins.md) ·
[E. Package overlay](appendix/E-package-overlay.md).
[Index](README.md) · previous: [5. Merge](05-merge-aggregated.md) · next:
[7. Package overlay and sync](07-package-overlay-and-sync.md)

## 6.1 Preview the enterprise lab on the personal machine

```bash
cp $p/.bashrc $S/personal-bashrc-before
as_p env apply enterprise
```

Example:

```text
Append  .bashrc  (from enterprise)
Append  .claude/settings.json  (from enterprise)
Append  .gitconfig  (from enterprise)
Append  inventory/npm-globals.txt  (from enterprise)
Conflict .bashrc  (enterprise): variable EDITOR is set differently in target and enterprise
Conflict .claude/settings.json  (enterprise): .theme: target "dark" vs source "light"
Skip    .claude/projects/-home-me-repo-corp-api/memory/vpn.md  (boundary policy)
Apply enterprise to this machine (append): 0 new, 4 appended, 2 conflict(s), 1 skipped by policy.
Preview only. Add --apply to write these files (a snapshot is saved first).
```

**Check:** the target is now **this machine**, so its values (`vim`, `dark`) are kept. The enterprise VPN memory is
skipped: memory that comes from `enterprise` never enters `personal` (Appendix D). `cmp $p/.bashrc
$S/personal-bashrc-before` prints nothing (no change yet).

## 6.2 Apply it

```bash
as_p env apply enterprise --apply | tail -3
```

Example:

```text
Codex: 0 file(s)
Saved 7 file(s) to ~/uat-wsl/personal/.local/state/wsl-setup/snapshots/20261203T143606.086787Z
Done. Run wsl-setup setup --dry-run to see tools the overlay adds, then restart your shell.
```

**Check:** a snapshot was saved **before** writing. Note its name: step 6.7 uses it to roll back.

## 6.3 Look at what changed

```bash
cat $p/.bashrc
cat $p/.gitconfig
cat $p/.claude/settings.json
ls $p/.claude/projects/
cat $p/.config/wsl-setup/inventory/npm-globals.txt
bash -n $p/.bashrc && echo "bashrc is valid shell"
```

Example:

```text
export EDITOR=vim
alias ll="ls -l"

# Paths for tools installed by WSL Setup
export PATH="$HOME/.local/bin:$HOME/.local/share/wsl-setup/tools/bin:$PATH"
alias gs="git status"

# >>> wsl-setup merge: from enterprise >>>
export HTTPS_PROXY=http://proxy.corp.example:8080
corp_login() {
  echo "corp login"
}
# <<< wsl-setup merge: from enterprise <<<
[user]
	name = Me

# >>> wsl-setup merge: from enterprise >>>
[user]
	email = me@corp.example
[alias]
	st = status
# <<< wsl-setup merge: from enterprise <<<
{
  "theme": "dark",
  "permissions": {
    "allow": [
      "Bash(ls)",
      "Bash(kubectl get:*)"
    ]
  },
  "model": "opus"
}
-home-me-repo-personal-budget
-home-me-repo-tooling-notes
@google/gemini-cli:gemini

# >>> wsl-setup merge: from enterprise >>>
corp-cli:corp
# <<< wsl-setup merge: from enterprise <<<
bashrc is valid shell
```

**Check:**
- `.bashrc`: your lines untouched, `EDITOR` still `vim`, the enterprise proxy and the **whole** `corp_login`
  function inside one marked block;
- `.gitconfig`: `email` came with its `[user]` header. Git accepts a section that appears twice, so `user.email`
  lands in the right section (`git config -f $p/.gitconfig user.email` prints `me@corp.example`);
- `settings.json`: allow lists unioned, `model` added, `theme` kept `dark`;
- no `-home-me-repo-corp-api` folder;
- the package overlay gained `corp-cli` in a block; the real install happens only when you run `setup` (7.1).

## 6.4 Applying twice changes nothing

```bash
as_p env apply enterprise
cp $p/.bashrc $S/b1; as_p env apply enterprise --apply >/dev/null; cmp $S/b1 $p/.bashrc && echo identical
```

Example:

```text
Conflict .bashrc  (enterprise): variable EDITOR is set differently in target and enterprise
Conflict .claude/settings.json  (enterprise): .theme: target "dark" vs source "light"
Skip    .claude/projects/-home-me-repo-corp-api/memory/vpn.md  (boundary policy)
Apply enterprise to this machine (append): 0 new, 0 appended, 2 conflict(s), 1 skipped by policy.
Preview only. Add --apply to write these files (a snapshot is saved first).
identical
```

**Check:** `0 new, 0 appended` and the file is byte-identical. When the enterprise lab changes later, rerunning
replaces the `from enterprise` block with the new content instead of adding a second one.

## 6.5 Replace mode (preview only)

```bash
as_p env apply enterprise --mode replace
```

Example:

```text
Replace .bashrc  (with enterprise's copy)
Replace .claude/settings.json  (with enterprise's copy)
Replace .gitconfig  (with enterprise's copy)
Replace inventory/npm-globals.txt  (with enterprise's copy)
Skip    .claude/projects/-home-me-repo-corp-api/memory/vpn.md  (boundary policy)
Apply enterprise to this machine (replace): 0 new, 0 appended, 4 replaced, 0 conflict(s), 1 skipped by policy.
Preview only. Add --apply to write these files (a snapshot is saved first).
```

**Check:** four whole-file replacements, no conflicts (replace doesn't merge), boundaries still apply. Files that
exist only on this machine are left alone in both modes. Use replace to make a machine look exactly like the lab,
for example a fresh enterprise laptop. **Don't** apply it here.

## 6.6 The enterprise machine takes the aggregated lab

Give the enterprise machine the aggregated key, then apply:

```bash
mkdir -p -m 700 $e/.local/state/wsl-setup/keys
cp -p $p/.local/state/wsl-setup/keys/aggregated.key $e/.local/state/wsl-setup/keys/
as_e env apply aggregated --apply | grep -v '^Dotfiles\|^Claude:\|^Codex:'
cat $e/.config/wsl-setup/origins.json
ls $e/.claude/projects
```

Example:

```text
Create  .claude/projects/-home-me-repo-tooling-notes/memory/tools.md  (from aggregated)
Create  .npmrc  (from aggregated)
Create  .zshrc  (from aggregated)
Append  .bashrc  (from aggregated)
Append  .claude/settings.json  (from aggregated)
Append  inventory/npm-globals.txt  (from aggregated)
Conflict .bashrc  (aggregated): variable EDITOR is set differently in target and aggregated
Conflict .claude/settings.json  (aggregated): .theme: target "light" vs source "dark"
Apply aggregated to this machine (append): 3 new, 3 appended, 2 conflict(s), 0 skipped by policy.
Saved 4 file(s) to ~/uat-wsl/enterprise/.local/state/wsl-setup/snapshots/20261203T143634.203305Z
Done. Run wsl-setup setup --dry-run to see tools the overlay adds, then restart your shell.
{
  ".claude/projects/-home-me-repo-tooling-notes/memory/tools.md": "personal",
  ".npmrc": "personal",
  ".zshrc": "personal"
}
-home-me-repo-corp-api
-home-me-repo-tooling-notes
```

**Check:**
- the enterprise machine received the non-private personal memory (`tools.md`), never `budget.md` (it isn't in
  the aggregated archive at all);
- `origins.json` remembers that those files came from `personal`. If the enterprise machine later exports itself,
  the archive keeps that origin, so the rules still know where each file came from (Appendix D).

## 6.7 Roll back an apply by hand

There is no `env undo` yet (finding F-8). The snapshot from 6.2 holds the files exactly as they were before:

```bash
ls $p/.local/state/wsl-setup/snapshots
snap=$(ls $p/.local/state/wsl-setup/snapshots | sort | tail -1)   # the one saved in 6.2 (6.4 saved none: nothing changed)
echo "$snap"
diff $S/personal-bashrc-before $p/.local/state/wsl-setup/snapshots/$snap/home/.bashrc && echo "snapshot = before"
```

Example:

```text
20261203T144546.645839Z
20261203T144550.815853Z
20261203T144604.235152Z
20261203T144604.235152Z
snapshot = before
```

To restore one file: `cp -p $p/.local/state/wsl-setup/snapshots/$snap/home/.bashrc $p/.bashrc`. For the overlay,
delete or edit `$p/.config/wsl-setup/inventory/npm-globals.txt` by hand; it isn't part of snapshots.

**Check:** the newest snapshot is the one printed in 6.2 and holds the pre-apply `.bashrc` (`snapshot = before`).
**Don't restore now:** file 7 relies on the applied overlay.
