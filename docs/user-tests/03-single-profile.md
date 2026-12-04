# 3. The single-slot profile (`profile`)

<!-- version: 1.0.0 -->
The original workflow: one key, one `profile.tar.gpg` at the root of the private repo. Your enterprise lab is stored
this way today. It still works and is still read by `env` as the `enterprise` environment.
Concepts: [B. Archives](appendix/B-archives-and-manifests.md) · [F. Snapshots vs profiles](appendix/F-snapshots-profiles-sync.md).
[Index](README.md) · previous: [2. Snapshots](02-snapshots.md) · next: [4. Environments](04-environments.md)

## 3.1 Create the key

```bash
as_p profile keygen
ls -l $p/.local/state/wsl-setup/profile.key | cut -c1-10
```

Example:

```text
Created key: ~/uat-wsl/personal/.local/state/wsl-setup/profile.key. Keep a separate secure copy for new instances.
-rw-------
```

**Check:** mode `600`. The key is a random passphrase in a file; GnuPG uses it for symmetric AES-256 encryption.

## 3.2 Export the latest snapshot

```bash
as_p profile export $S/legacy-repo/profile.tar.gpg
file $S/legacy-repo/profile.tar.gpg | cut -d: -f2
```

Example:

```text
Exported 20261203T143259.834482Z to ~/uat-wsl/legacy-repo/profile.tar.gpg
 PGP symmetric key encrypted data - AES with 256-bit key salted & iterated - SHA512 .
```

**Check:** the output names the newest snapshot; the file is encrypted. A destination with another name is refused:

```bash
as_p profile export $S/legacy-repo/other.gpg; echo "exit=$?"
```

```text
Profile error: Choose a destination named profile.tar.gpg, separate from the key.
exit=1
```

## 3.3 Preview a restore on the other machine

The enterprise machine needs the same key. Copy it out of band (here: a file in the sandbox).

```bash
cp $p/.local/state/wsl-setup/profile.key $S/shared.key && chmod 600 $S/shared.key
as_e profile restore --archive $S/legacy-repo/profile.tar.gpg --key $S/shared.key
```

Example:

```text
Profile contains 7 file(s). 7 file(s) would change.
Replace .bashrc
Replace .gitconfig
Create .npmrc
Create .zshrc
Create .claude/projects/-home-me-repo-personal-budget/memory/budget.md
Create .claude/projects/-home-me-repo-tooling-notes/memory/tools.md
Replace .claude/settings.json
```

**Check:** preview only (no `--apply`), nothing written: `cat $e/.bashrc` is unchanged.
**Note (finding F-7):** look at the `Create …personal-budget…` line. The single-slot restore has **no boundary
rules**: it would copy personal project memory onto the enterprise machine, and it **replaces** whole files. That's
why porting between environments should use `env apply` (file 6), which appends and respects boundaries. Don't add
`--apply` here.

## 3.4 The key must be private

```bash
chmod 644 $S/shared.key
as_e profile restore --archive $S/legacy-repo/profile.tar.gpg --key $S/shared.key; echo "exit=$?"
chmod 600 $S/shared.key
```

Example:

```text
Profile error: The key must be a regular file owned by this user with mode 600.
exit=1
```

**Check:** refused before any decryption; a key other users can read is treated as compromised.

## 3.5 The wrong key

```bash
head -c 40 /dev/urandom | base64 > $S/wrong.key && chmod 600 $S/wrong.key
as_e profile restore --archive $S/legacy-repo/profile.tar.gpg --key $S/wrong.key; echo "exit=$?"
```

Example:

```text
gpg: decryption failed: Bad session key
Profile error: Command '['gpg', '--no-options', '--homedir', '/tmp/wsl-setup-profile-0z0725lf/gnupg', '--batch', '--quiet', '--no-symkey-cache', '--pinentry-mode', 'loopback', '--passphrase-file', '~/uat-wsl/wrong.key', '--output', '/tmp/wsl-setup-profile-0z0725lf/profile.tar', '--decrypt', '~/uat-wsl/legacy-repo/profile.tar.gpg']' returned non-zero exit status 2.
exit=1
```

**Check:** exit 1 and nothing restored. The first line (`Bad session key`) is the real reason.
**Finding F-6:** the second line dumps the whole `gpg` command. It's harmless (no secret is in it; the key is passed
as a file path) but noisy. `env` commands give the same message with a wrong key.
