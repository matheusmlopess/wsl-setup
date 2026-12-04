# 4. Named environments: init, keys, export, list, diff

<!-- version: 1.0.0 -->
Concepts: [A. Environments and keys](appendix/A-environments-and-keys.md) ·
[B. Archives](appendix/B-archives-and-manifests.md) · [D. Boundaries](appendix/D-boundaries-and-origins.md).
[Index](README.md) · previous: [3. Single profile](03-single-profile.md) · next:
[5. Merge and the aggregated lab](05-merge-aggregated.md)

## 4.1 Nothing works until the machine is named

```bash
as_p env list; echo "exit=$?"
```

Example:

```text
Environment error: Pass --repo-dir or run wsl-setup env init NAME --repo-dir PATH.
exit=1
```

**Check:** exit 1 and nothing written: `ls $p/.config/wsl-setup` shows only `inventory` (no `env.json` yet).

## 4.2 Name each machine

```bash
as_p env init personal   --repo-dir $S/profile-repo
as_e env init enterprise --repo-dir $S/profile-repo
as_p env init Personal; echo "exit=$?"
cat $p/.config/wsl-setup/env.json
```

Example:

```text
This machine is the personal environment. Profile checkout: ~/uat-wsl/profile-repo
This machine is the enterprise environment. Profile checkout: ~/uat-wsl/profile-repo
Environment error: Invalid environment name: 'Personal'. Use lowercase letters, digits and dashes.
exit=1
{
  "blocked_origins": {
    "personal": [
      "enterprise"
    ]
  },
  "private_memory": {
    "personal": [
      "*-repo-personal",
      "*-repo-personal-*"
    ]
  },
  "profile_repo": "~/uat-wsl/profile-repo",
  "this": "personal"
}
```

**Check:** `env.json` holds the machine's name, the checkout, and the two default boundary rules (Appendix D). Both
fake machines share one profile repo, exactly like your two real machines share `wsl-setup-profile` on GitHub.

## 4.3 One key per environment

```bash
as_p env keygen personal
as_e env keygen enterprise
as_p env keygen aggregated
as_p env keygen personal; echo "exit=$?"
```

Example:

```text
Created key: ~/uat-wsl/personal/.local/state/wsl-setup/keys/personal.key. Keep a separate secure copy; machines that read personal need it.
Created key: ~/uat-wsl/enterprise/.local/state/wsl-setup/keys/enterprise.key. Keep a separate secure copy; machines that read enterprise need it.
Created key: ~/uat-wsl/personal/.local/state/wsl-setup/keys/aggregated.key. Keep a separate secure copy; machines that read aggregated need it.
Environment error: A key for personal already exists: ~/uat-wsl/personal/.local/state/wsl-setup/keys/personal.key. It was kept.
exit=1
```

**Check:** an existing key is never overwritten (an overwritten key would make every archive made with it
unreadable). The aggregated key is created on the personal machine because that's where you'll build it.

## 4.4 Export each machine as its own environment

```bash
as_p env export personal              # preview
as_p env export personal --apply
as_e env export enterprise --apply
ls $S/profile-repo/envs/*/
```

Example:

```text
Would export 7 file(s) and 1 inventory list(s) to ~/uat-wsl/profile-repo/envs/personal/profile.tar.gpg. Add --apply.
Dotfiles: 4 file(s)
Claude: 3 file(s)
Codex: 0 file(s)
Saved 7 file(s) to ~/uat-wsl/personal/.local/state/wsl-setup/snapshots/20261203T143326.116691Z
Wrote ~/uat-wsl/profile-repo/envs/personal/profile.tar.gpg (7 file(s), 1 inventory list(s)).
Review, then publish it yourself: git -C ~/uat-wsl/profile-repo add -- envs/personal && git -C ~/uat-wsl/profile-repo commit -m 'Update personal environment' && git -C ~/uat-wsl/profile-repo push
…
Wrote ~/uat-wsl/profile-repo/envs/enterprise/profile.tar.gpg (4 file(s), 1 inventory list(s)).
…
~/uat-wsl/profile-repo/envs/enterprise/:
profile.tar.gpg

~/uat-wsl/profile-repo/envs/personal/:
profile.tar.gpg
```

**Check:**
- the preview wrote nothing; `--apply` saved a snapshot first, then wrote the archive;
- the personal archive keeps the personal budget memory (it is the owner, Appendix D);
- nothing was committed: `git -C $S/profile-repo status --short` shows two untracked `envs/` folders. The command only
  prints the git commands; publishing is your decision.

## 4.5 A machine can't overwrite another environment

The mistake this prevents: on the personal machine, typing `export enterprise` would replace the enterprise lab with
your personal settings (finding F-1).

```bash
as_p env export enterprise; echo "exit=$?"
```

Example:

```text
Environment error: This machine is personal. Exporting it as enterprise would replace the enterprise environment. To add this machine's settings to enterprise, use: wsl-setup env merge @local --into enterprise. Pass --overwrite-other only if replacing it is what you want.
exit=1
```

**Check:** refused, exit 1, and `envs/enterprise/profile.tar.gpg` keeps its timestamp (`ls -l --time-style=+%T`).

## 4.6 List environments from each machine

A machine can only read environments whose key it holds. Give the personal machine a copy of the enterprise key (on
real machines: copy it out of band, never through git):

```bash
mkdir -p -m 700 $p/.local/state/wsl-setup/keys
cp -p $e/.local/state/wsl-setup/keys/enterprise.key $p/.local/state/wsl-setup/keys/
as_p env list
as_e env list
```

Example:

```text
enterprise       1027 bytes  committed not yet  key present
personal         3341 bytes  committed not yet  key present
This machine: personal
enterprise       1027 bytes  committed not yet  key present
personal         3341 bytes  committed not yet  no key here
This machine: enterprise
```

**Check:** the enterprise machine can't read `personal` (no key), which is the point: your personal settings stay
unreadable at work unless you copy the key there yourself. After you commit an archive, `committed not yet` becomes the
commit date.

## 4.7 Compare two environments

```bash
as_p env diff enterprise personal
```

Example:

```text
Only in enterprise: .claude/projects/-home-me-repo-corp-api/memory/vpn.md
Only in personal: .claude/projects/-home-me-repo-personal-budget/memory/budget.md
Only in personal: .claude/projects/-home-me-repo-tooling-notes/memory/tools.md
Only in personal: .npmrc
Only in personal: .zshrc
Differs: .bashrc
Differs: .claude/settings.json
Differs: .gitconfig
Only in enterprise: npm-globals.txt corp-cli
Only in personal: npm-globals.txt @google/gemini-cli
1 only in enterprise, 4 only in personal, 3 differ. Contents are not shown; they can hold credentials.
```

**Check:** paths and package names only. Search the output for `proxy.corp` or `nano`: they must not appear.
`.npmrc` and `.zshrc` exist only on personal because `setup` ran there in 1.4 and not on enterprise.

## 4.8 Compare with the live machine (`@local`)

```bash
as_p env diff personal @local
printf 'alias k=kubectl\n' >> $p/.bashrc
as_p env diff personal @local
```

Example:

```text
0 only in personal, 0 only in @local, 0 differ. Contents are not shown; they can hold credentials.
Differs: .bashrc
0 only in personal, 0 only in @local, 1 differ. Contents are not shown; they can hold credentials.
```

**Check:** right after an export the archive equals the machine; one local edit shows as one difference. `@local`
reads the files directly and writes nothing (no snapshot).

## 4.9 Reading without the key

```bash
as_e env diff enterprise personal; echo "exit=$?"
```

Example:

```text
Environment error: No key for personal. Copy it to ~/uat-wsl/enterprise/.local/state/wsl-setup/keys/personal.key (mode 600) or create one with wsl-setup env keygen personal.
exit=1
```

**Check:** the message names the exact key path. **Don't** follow the second suggestion here: a *new* `personal` key
on the enterprise machine can't open the existing personal archive; it would only let that machine create a different
one.
