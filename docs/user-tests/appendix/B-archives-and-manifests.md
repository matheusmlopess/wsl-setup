# Appendix B. What is inside an archive

<!-- version: 1.0.0 -->
[Index](../README.md) · used in steps 2.1, 3.x, 4.4, 10.3

## Definition

An **archive** is one encrypted file (`profile.tar.gpg`) holding a set of configuration files from a home folder, a checksum for each, and, for environments, a package overlay and the origin of every file. Snapshots, single-slot profiles and environments all share this shape; only the encryption and the extra fields differ.

## Where it fits

`snapshot save` writes the unencrypted form (step 2.2), `profile export` the format-1 archive (3.2), `env export`/`env merge` the format-2 archive (4.4, 5.2). Every read re-checks the checksums, which is why tampering is detected (2.5).

## Layers

```text
profile.tar.gpg                       ← GnuPG, symmetric AES-256, passphrase = the key file's content
└── profile.tar                       ← plain tar, only ever written to a private temp dir
    ├── manifest.json                 ← list of files with checksums (below)
    ├── home/.bashrc                  ← one member per file, paths relative to HOME
    ├── home/.claude/settings.json
    ├── home/.claude/projects/<project>/memory/<note>.md
    └── inventory/npm-globals.txt     ← format 2 only: the package overlay
```

## manifest.json

Format 1 (`profile export`, and every snapshot):

```json
{"version": "20261203T143259.834482Z",
 "files": [{"group": "Dotfiles", "path": ".bashrc", "sha256": "…", "bytes": 152, "original_mode": "0o644"}]}
```

Format 2 (`env export` / `env merge`) adds the environment name, an **origin** per file, and the overlay:

```json
{"format": 2, "env": "aggregated", "version": "20261203T143326.116691Z",
 "files": [{"group": "Claude", "path": ".claude/projects/-home-me-repo-tooling-notes/memory/tools.md",
            "origin": "personal", "sha256": "…", "bytes": 26, "original_mode": "0o644"}],
 "inventory": [{"name": "npm-globals.txt", "sha256": "…"}]}
```

| Field | Used for |
|---|---|
| `sha256` | every file is re-hashed on read; one changed byte rejects the whole archive |
| `origin` | the environment a file first came from: drives the boundary rules (Appendix D) |
| `original_mode` | restored files are written as private copies (group/other bits removed) |
| `inventory` | which overlay lists travel with this environment (Appendix E) |

`env` reads both formats; a format-1 archive gets `origin` = the environment name. The old `profile restore` reads
format 1 only. That's one reason to upgrade the enterprise machine before it receives format-2 archives.

## What can ever be in an archive (allowlist)

| Group | Paths |
|---|---|
| Dotfiles | `.bashrc .bash_aliases .bash_profile .bash_login .profile .zshrc .zshenv .zprofile .zlogin .gitconfig .npmrc` |
| Claude | `.claude/CLAUDE.md .claude/settings.json .claude/settings.local.json`, `.claude/rules/**/*.md`, `.claude/projects/*/memory/**/*.md` |
| Codex | `.codex/config.toml .codex/AGENTS.md .codex/AGENTS.override.md`, `.codex/rules/**/*.rules`, `.codex/memories/**/*.md` |
| Inventory | `packages-desired.txt npm-globals.txt python-globals.txt` |

Anything else is rejected on read, including paths with `..`, absolute paths, symlinks and duplicates. SSH keys,
`gh` tokens, `.env` files and shell history can't be included, by design.

## The legacy file

`wsl-setup-profile/profile.tar.gpg` (at the root) is a format-1 archive made by `profile export`. `env` treats it
as `enterprise` when `envs/enterprise/` doesn't exist. Moving it is a plain `git mv profile.tar.gpg
envs/enterprise/`, after the enterprise machine runs a wsl-setup with `env`.

## Look inside one yourself (sandbox)

```bash
cd ~/uat-wsl && mkdir -p peek/gnupg && chmod 700 peek/gnupg && cd peek
gpg --homedir ./gnupg --batch --pinentry-mode loopback --passphrase-file ~/uat-wsl/personal/.local/state/wsl-setup/keys/aggregated.key \
    -o agg.tar -d ~/uat-wsl/profile-repo/envs/aggregated/profile.tar.gpg
tar -tf agg.tar
tar -xOf agg.tar manifest.json | jq '.env, (.files[] | [.path, .origin] | @tsv)'
cd .. && rm -rf peek
```

Rehearsal output (shortened):

```text
manifest.json
home/.bashrc
home/.claude/projects/-home-me-repo-corp-api/memory/vpn.md
…
inventory/npm-globals.txt
"aggregated"
".bashrc\tenterprise"
".claude/projects/-home-me-repo-corp-api/memory/vpn.md\tenterprise"
".claude/projects/-home-me-repo-tooling-notes/memory/tools.md\tpersonal"
…
```

`--homedir ./gnupg` keeps GnuPG from touching your real `~/.gnupg` (wsl-setup does the same internally).
**Don't** do this with real archives in a shared folder: `agg.tar` is plain text.

## Common mistakes

- **Editing an archive by hand.** Any change breaks a checksum and the whole archive is rejected. Re-export or re-merge instead.
- **Leaving a decrypted `.tar` around** after looking inside (see above). It holds your settings in plain text.
- **Expecting a format-2 archive to work with an old wsl-setup.** Upgrade the machine first; until then keep using the legacy root file there.
