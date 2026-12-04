# 0. Setup: the sandbox and two fake machines

<!-- version: 1.0.0 -->
[Index](README.md) · next: [1. Install and health](01-install-and-health.md)

Every test from 1 to 9 runs against folders under `~/uat-wsl`. A "machine" is just a folder used as `HOME`, so
`wsl-setup` reads and writes its dotfiles, snapshots, keys and config there instead of in your real home.

```text
~/uat-wsl/
├── personal/        HOME of the fake personal machine
├── enterprise/      HOME of the fake enterprise machine
├── profile-repo/    stands in for ~/repo/tooling/wsl-setup-profile (a plain local git repo, no remote)
├── legacy-repo/     for the single-profile tests in file 3
├── gh-home/         HOME for the token switcher tests (file 8)
└── ghbin/gpg        sandbox-only GnuPG wrapper (file 8)
```

## 0.1 Prerequisites

```bash
command -v git python3 gpg jq gh claude codex
gpg --version | head -1
git -C ~/repo/tooling/wsl-setup log -1 --oneline
git -C ~/repo/tooling/GPTplugins log -1 --oneline
```

Example:

```text
/usr/bin/git
/usr/bin/python3
/usr/bin/gpg
/usr/bin/jq
/usr/bin/gh
/home/you/.local/bin/claude
/usr/bin/codex
gpg (GnuPG) 2.4.4
269a236 Document optional switcher integration and refresh workflow
56a4f22 Document optional switcher integration and refresh workflow
```

**Check:** every command is found. `codex` is only needed for 9.4; `claude` only for 9.x.
**If it differs:** a newer commit is fine. If the `env` command is missing in step 1.1, you are on a checkout without
the 2026-12-03 work.

## 0.2 Create the two machines

Paste the whole block. It makes small, fake but realistic configurations that differ in useful ways: a shared alias,
an `EDITOR` that is set differently, an enterprise-only proxy and shell function, a `.gitconfig` that gains keys, two
Claude settings files with one real conflict, one private personal project memory, and one package each in the
per-environment overlay.

```bash
S=~/uat-wsl; rm -rf "$S"; mkdir -p "$S" && cd "$S"
mkdir -p personal enterprise profile-repo legacy-repo && git -C profile-repo init -q -b main && git -C legacy-repo init -q -b main
p=$S/personal; e=$S/enterprise
mkdir -p $p/.claude/projects/-home-me-repo-personal-budget/memory $p/.claude/projects/-home-me-repo-tooling-notes/memory \
         $e/.claude/projects/-home-me-repo-corp-api/memory $p/.config/wsl-setup/inventory $e/.config/wsl-setup/inventory
printf 'export EDITOR=vim\nalias ll="ls -l"\n' > $p/.bashrc
printf 'export EDITOR=nano\nalias ll="ls -l"\nexport HTTPS_PROXY=http://proxy.corp.example:8080\ncorp_login() {\n  echo "corp login"\n}\n' > $e/.bashrc
printf '[user]\n\tname = Me\n' > $p/.gitconfig
printf '[user]\n\tname = Me\n\temail = me@corp.example\n[alias]\n\tst = status\n' > $e/.gitconfig
printf '{"theme": "dark", "permissions": {"allow": ["Bash(ls)"]}}\n' > $p/.claude/settings.json
printf '{"theme": "light", "model": "opus", "permissions": {"allow": ["Bash(kubectl get:*)"]}}\n' > $e/.claude/settings.json
printf 'Budget review is on Sundays.\n' > $p/.claude/projects/-home-me-repo-personal-budget/memory/budget.md
printf 'Prefer ripgrep over grep.\n'    > $p/.claude/projects/-home-me-repo-tooling-notes/memory/tools.md
printf 'The corp API needs the VPN.\n'  > $e/.claude/projects/-home-me-repo-corp-api/memory/vpn.md
printf '@google/gemini-cli:gemini\n' > $p/.config/wsl-setup/inventory/npm-globals.txt
printf 'corp-cli:corp\n'             > $e/.config/wsl-setup/inventory/npm-globals.txt
find "$S" -name .git -prune -o -type f -print | sort | sed "s#$S#~/uat-wsl#"
```

Example:

```text
~/uat-wsl/enterprise/.bashrc
~/uat-wsl/enterprise/.claude/projects/-home-me-repo-corp-api/memory/vpn.md
~/uat-wsl/enterprise/.claude/settings.json
~/uat-wsl/enterprise/.config/wsl-setup/inventory/npm-globals.txt
~/uat-wsl/enterprise/.gitconfig
~/uat-wsl/personal/.bashrc
~/uat-wsl/personal/.claude/projects/-home-me-repo-personal-budget/memory/budget.md
~/uat-wsl/personal/.claude/projects/-home-me-repo-tooling-notes/memory/tools.md
~/uat-wsl/personal/.claude/settings.json
~/uat-wsl/personal/.config/wsl-setup/inventory/npm-globals.txt
~/uat-wsl/personal/.gitconfig
```

**Check:** 11 files, 5 under `enterprise/` and 6 under `personal/`. The two git repos are empty, so they print
nothing. The folder `-home-me-repo-personal-budget` is named the way Claude Code names the
memory folder of a project at `~/repo/personal/budget`. That name is what the boundary rules match (Appendix D).

## 0.3 Helper functions

Paste these into the same terminal. Re-paste them if you open a new terminal.

```bash
S=~/uat-wsl; p=$S/personal; e=$S/enterprise; W=~/repo/tooling/wsl-setup/wsl-setup
as_p() { HOME=$p bash "$W" "$@"; }      # run wsl-setup as the personal machine
as_e() { HOME=$e bash "$W" "$@"; }      # run wsl-setup as the enterprise machine
as_p --help | head -3
```

Example:

```text
Usage: wsl-setup <command> [options]

  install-cli    Add this command to ~/.local/bin
```

**Check:** the help prints. From here on, `as_p …` means "on the personal machine" and `as_e …` means "on the
enterprise machine".
**Why `bash "$W"` and not `wsl-setup`:** your real `~/.local/bin/wsl-setup` works too, but calling the checkout
directly makes it obvious which code you're testing.
