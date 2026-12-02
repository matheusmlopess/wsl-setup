# WSL Setup

Set up, check, and back up a WSL or Linux development environment. Run `wsl-setup` from any directory.

## Quick start

```text
Clone tool --> Install launcher --> Preview setup --> Install --> Check
```

```bash
git clone https://github.com/matheusmlopess/wsl-setup ~/repo/wsl_setup
bash ~/repo/wsl_setup/wsl-setup install-cli
wsl-setup setup --dry-run
wsl-setup setup
wsl-setup check
```

Supports APT, DNF, Pacman, and Zypper. Add `~/.local/bin` to your PATH if the launcher is missing.

## Features

| Feature | Command | Description |
|---|---|---|
| Setup | `setup` | Installs packages and optional tools, configures shell PATH, and records changes for rollback. |
| Health check | `check` | Checks packages and tool startup. `--shell-smoke` checks fresh Bash and Zsh sessions. |
| Local versions | `snapshot save` | Saves selected dotfiles, Claude settings and memories, and Codex configuration and memories. |
| Snapshot diff | `snapshot diff` | Highlights additions and removals between the two latest saved versions. |
| Encrypted profile | `profile export`, `profile restore` | Moves a personal configuration between machines using an encrypted archive and a separate key. |
| Inventory sync | `sync --dry-run` | Previews package inventory changes. Live sync supports private GitHub and local Git remotes. |
| Rollback | `teardown --dry-run` | Previews which setup changes can be undone. Run `teardown` to apply. |
| Agent workflows | [AGENTS.md](AGENTS.md) | Guides Codex and Claude Code through the same commands. |

## Save and compare

```text
Set up --> Check --> Save a version --> Change config --> Save again --> Diff
              |
              +--> Preview rollback --> Apply rollback
```

Run `wsl-setup snapshot verify` to check the latest saved version. Diffs can show sensitive settings or memory text.

## Restore on another machine

```text
Public tool repo ----------------------> Install launcher
Private repo [encrypted profile] ------> Preview restore --> Apply
Separate key --------------------------> Decrypt profile
```

Transfer the key separately. Restore previews file changes and backs up existing configuration before applying. See the [encrypted profile walkthrough](docs/usage.md#reuse-a-private-profile-on-a-new-instance).

[Full usage guide](docs/usage.md) | [Agent instructions](AGENTS.md) | [Starter templates](templates/README.md)
