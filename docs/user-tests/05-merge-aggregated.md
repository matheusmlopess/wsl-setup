# 5. Merge: the aggregated lab and updating one environment from another

<!-- version: 1.0.0 -->
`env merge SRC... --into TARGET` takes TARGET (empty if it doesn't exist yet) and adds what each source has and
TARGET lacks. It never deletes. Concept: [C. Merge rules](appendix/C-merge-rules.md) ·
[D. Boundaries](appendix/D-boundaries-and-origins.md).
[Index](README.md) · previous: [4. Environments](04-environments.md) · next: [6. Apply and port](06-apply-and-port.md)

Start state: file 4 done; the personal machine holds the `personal`, `enterprise` and `aggregated` keys.
Undo the extra alias from 4.8 so the personal archive and machine agree again:

```bash
sed -i '/alias k=kubectl/d' $p/.bashrc
```

## 5.1 Preview the aggregated lab

```bash
as_p env merge enterprise personal --into aggregated
```

Example:

```text
Create  .bashrc  (from enterprise)
Create  .claude/projects/-home-me-repo-corp-api/memory/vpn.md  (from enterprise)
Create  .claude/settings.json  (from enterprise)
Create  .gitconfig  (from enterprise)
Create  inventory/npm-globals.txt  (from enterprise)
Create  .claude/projects/-home-me-repo-tooling-notes/memory/tools.md  (from personal)
Create  .npmrc  (from personal)
Create  .zshrc  (from personal)
Append  .bashrc  (from personal)
Append  .claude/settings.json  (from personal)
Append  inventory/npm-globals.txt  (from personal)
Conflict .bashrc  (personal): variable EDITOR is set differently in target and personal
Conflict .claude/settings.json  (personal): .theme: target "light" vs source "dark"
Skip    .claude/projects/-home-me-repo-personal-budget/memory/budget.md  (boundary policy)
New aggregated: 8 new, 3 appended, 2 conflict(s), 1 skipped by policy.
Preview only. Add --apply to write the encrypted archive.
```

How to read it: sources are applied **in the order given**. Enterprise goes first into an empty target, so its files
are created as they are. Personal then adds what is missing.

**Check:**
- `Append .bashrc (from personal)`: the personal PATH block and `alias gs` are added (not conflicts);
- exactly **two** conflicts: `EDITOR` (vim vs nano) and `theme` (light vs dark). The target, built from enterprise,
  keeps `nano` and `light`;
- the conflict lines name the setting but never print a shell value (the JSON line shows short values because settings
  are not shell secrets; see Appendix C);
- the personal budget memory is skipped (Appendix D).

**Try:** swap the order (`merge personal enterprise --into aggregated`) and the personal values win the conflicts.
Order is how you choose which machine is the base.

## 5.2 Write it

```bash
as_p env merge enterprise personal --into aggregated --apply | tail -3
```

Example:

```text
New aggregated: 8 new, 3 appended, 2 conflict(s), 1 skipped by policy.
Wrote ~/uat-wsl/profile-repo/envs/aggregated/profile.tar.gpg (7 file(s), 1 inventory list(s)).
Review, then publish it yourself: git -C ~/uat-wsl/profile-repo add -- envs/aggregated && …
```

**Check:** 7 files = 8 created minus the skipped budget memory. The archive is encrypted with the `aggregated` key.

## 5.3 Rerunning changes nothing

```bash
as_p env merge enterprise personal --into aggregated
```

Example:

```text
Conflict .bashrc  (personal): variable EDITOR is set differently in target and personal
Conflict .claude/settings.json  (personal): .theme: target "light" vs source "dark"
Skip    .claude/projects/-home-me-repo-personal-budget/memory/budget.md  (boundary policy)
Update aggregated: 0 new, 0 appended, 2 conflict(s), 1 skipped by policy.
Preview only. Add --apply to write the encrypted archive.
```

**Check:** `0 new, 0 appended`. Conflicts are reported every time until you resolve them, so you don't forget them.
(Finding F-2: before the fix, reruns kept reporting `Append`, because blocks moved around.)

## 5.4 Let one source win: `--prefer`

```bash
as_p env merge personal --into aggregated --prefer personal --apply | tail -4
as_p env merge personal --into aggregated --prefer personal | tail -3
```

Example:

```text
Skip    .claude/projects/-home-me-repo-personal-budget/memory/budget.md  (boundary policy)
Update aggregated: 0 new, 2 appended, 2 conflict(s), 1 skipped by policy.
Wrote ~/uat-wsl/profile-repo/envs/aggregated/profile.tar.gpg (7 file(s), 1 inventory list(s)).
Review, then publish it yourself: …
Skip    .claude/projects/-home-me-repo-personal-budget/memory/budget.md  (boundary policy)
Update aggregated: 0 new, 0 appended, 1 conflict(s), 1 skipped by policy.
Preview only. Add --apply to write the encrypted archive.
```

**Check:** the first run appends the personal values (`theme` becomes `dark`, `export EDITOR=vim` goes into the
personal block). On the second run only **one** conflict is left: `EDITOR`. In a shell file nothing is ever deleted,
so `EDITOR=nano` is still there above the block. The later `EDITOR=vim` wins when the shell starts, and the line is
reported so you can delete `nano` by hand if you want. JSON has no such leftovers, so `theme` is resolved.

## 5.5 Personal memory never reaches the aggregated lab

```bash
as_p env diff aggregated personal
```

Example:

```text
Only in aggregated: .claude/projects/-home-me-repo-corp-api/memory/vpn.md
Only in personal: .claude/projects/-home-me-repo-personal-budget/memory/budget.md
Differs: .bashrc
Differs: .claude/settings.json
Differs: .gitconfig
Only in aggregated: npm-globals.txt corp-cli
1 only in aggregated, 1 only in personal, 3 differ. Contents are not shown; they can hold credentials.
```

**Check:** `budget.md` is only in personal; the enterprise VPN memory is in aggregated. Both overlay packages are in
aggregated (`gemini` is in both, so only `corp-cli` is listed as extra).

## 5.6 The target can't be a source

```bash
as_p env merge aggregated --into aggregated; echo "exit=$?"
```

Example:

```text
Environment error: The target cannot also be a source.
exit=1
```

**Check:** refused, and `envs/aggregated/profile.tar.gpg` keeps its timestamp.

## 5.7 Add this machine's new settings to its own environment

`@local` works as a source. This is how you update `personal` after changing the machine, without replacing it:

```bash
printf 'alias k=kubectl\n' >> $p/.bashrc
as_p env merge @local --into personal
sed -i '/alias k=kubectl/d' $p/.bashrc
```

Example:

```text
Append  .bashrc  (from personal)
Update personal: 0 new, 1 appended, 0 conflict(s), 0 skipped by policy.
Preview only. Add --apply to write the encrypted archive.
```

**Check:** one append. The source is labelled `personal` (the machine's name), not `@local`.
**When to use which:** `env export personal --apply` replaces the personal archive with exactly what the machine has
now (deletions included). `env merge @local --into personal --apply` only adds. Use the merge when the archive holds
things this machine doesn't, for example after building it from several sources.
**The same works across environments:** `env merge personal --into enterprise --key enterprise=/path/to/key` updates
the enterprise lab with what personal has, minus personal memory. Running it on the personal machine needs only the
enterprise key there.
