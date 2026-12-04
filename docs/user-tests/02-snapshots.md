# 2. Snapshots

<!-- version: 1.0.0 -->
Local, dated, unencrypted copies of the selected files, kept in `~/.local/state/wsl-setup/snapshots` (mode 700).
Concept: [F. Snapshots vs profiles vs environments vs sync](appendix/F-snapshots-profiles-sync.md).
[Index](README.md) · previous: [1. Install and health](01-install-and-health.md) · next:
[3. Single profile](03-single-profile.md)

## 2.1 What would be saved

```bash
as_p snapshot save --dry-run
```

Example:

```text
Dotfiles: 4 file(s)
Claude: 3 file(s)
Codex: 0 file(s)
Destination: ~/uat-wsl/personal/.local/state/wsl-setup/snapshots
```

**Check:** 4 dotfiles (`.bashrc`, `.zshrc`, `.gitconfig`, `.npmrc`) and 3 Claude files (`settings.json` + two
memory files). The selection is an allowlist: see Appendix B for every path that can ever be included.

## 2.2 Save and list

```bash
as_p snapshot save
as_p snapshot list
```

Example:

```text
Dotfiles: 4 file(s)
Claude: 3 file(s)
Codex: 0 file(s)
Saved 7 file(s) to ~/uat-wsl/personal/.local/state/wsl-setup/snapshots/20261203T143258.638932Z
20261203T143258.638932Z
```

**Check:** one version, named by its UTC time; `ls -ld $p/.local/state/wsl-setup/snapshots` shows `drwx------`.

## 2.3 Verify

```bash
as_p snapshot verify
```

Example:

```text
Verified 7 file(s) in 20261203T143258.638932Z.
```

**Check:** every saved file still matches the checksum recorded in its `manifest.json`.

## 2.4 Change something and diff

```bash
printf 'alias gs="git status"\n' >> $p/.bashrc
as_p snapshot save >/dev/null
as_p snapshot diff --color never
```

Example:

```text
Comparing 20261203T143258.638932Z to 20261203T143259.834482Z

Changed: .bashrc
--- a/.bashrc
+++ b/.bashrc
@@ -3,3 +3,4 @@

 # Paths for tools installed by WSL Setup
 export PATH="$HOME/.local/bin:$HOME/.local/share/wsl-setup/tools/bin:$PATH"
+alias gs="git status"

1 file(s) changed.
```

**Check:** exactly one added line. Unlike `env diff`, `snapshot diff` **does** print contents, because both sides
are your own local files. Don't paste its output anywhere if your real files hold tokens.

## 2.5 A changed snapshot is detected

`snapshot list` prints the **newest first**. Tamper with the older one and verify it by name:

```bash
old=$(as_p snapshot list | tail -1)
printf 'TAMPER\n' >> $p/.local/state/wsl-setup/snapshots/$old/home/.bashrc
as_p snapshot verify "$old"; echo "exit=$?"
as_p snapshot verify; echo "exit=$?"
```

Example:

```text
Missing or changed: .bashrc
exit=1
Verified 7 file(s) in 20261203T143259.834482Z.
exit=0
```

**Check:** the tampered version fails with exit 1; the newest one (the default) still verifies.
**Mistake made in the rehearsal:** using `tail -1` and then running `verify` without a name checks the *newest*
version, which you didn't touch, so it passes. Always pass the version you changed.

Clean up the broken version so later steps start clean:

```bash
rm -rf $p/.local/state/wsl-setup/snapshots/$old
```
