# WSL Setup

Install and check a WSL or Linux development environment, version your settings, and restore them on a new machine. The `wsl-setup` command runs from any directory.

## Architecture

```mermaid
flowchart LR
    Public["Public GitHub repo: scripts and generic templates"] --> CLI["wsl-setup CLI"]
    Harness["Codex or Claude Code"] --> Agent["AGENTS.md"] --> CLI
    CLI --> Setup["Setup, check, and teardown"]
    Setup --> Host["System packages and user tools"]
    Setup --> Records["Local rollback records"]
    Home["Dotfiles, Claude settings and memory, Codex config and memory"] --> Snapshot["Local dated snapshots"]
    CLI --> Snapshot
    Snapshot --> Encrypt["Encrypt profile"]
    Key["Separate profile key"] --> Encrypt
    Encrypt --> Private["Private Git repo: profile.tar.gpg"]
    Private --> Restore["Preview and restore"]
    Key --> Restore
    Restore --> New["New machine"]
```

The public repo holds the tool. Dated snapshots stay local. The private repo holds an encrypted archive, and the key travels separately.

## Workflow

```mermaid
flowchart TD
    Clone["Clone public source and install launcher"] --> Plan["Preview setup"]
    Plan --> Apply["Run setup"]
    Apply --> Check["Check packages and tool startup"]
    Check --> Save["Save a snapshot"]
    Save --> Change["Change settings and save again"] --> Diff["Compare the latest two versions"]
    Save --> Export["Export an encrypted profile"] --> Push["Push to a private Git repo"]
    Push --> Preview["On a new machine, install the tool and preview the profile with the key"]
    Preview --> Restore["Apply: back up existing files and restore"]
    Check --> Rollback["Optional: preview teardown, then roll back"]
```

Terminal view:

```text
Clone --> Install launcher --> Preview setup --> Setup --> Check
                                                          |
                                                          +--> Save --> Save again --> Diff
                                                          +--> Preview teardown --> Roll back

Save --> Encrypt --> Private repo --> Preview on new machine --> Apply
          ^                            ^
          +----- Key kept separate ---+
```

## Features

| Feature | Command | Description |
|---|---|---|
| Setup | `setup` | Installs required packages and optional tools, sets shell PATH, and records changes for rollback. |
| Health check | `check` | Checks package inventory and tool startup. `--shell-smoke` also checks fresh Bash and Zsh sessions. |
| Local versions | `snapshot save` | Saves selected dotfiles, Claude settings and memories, and Codex configuration and memories. |
| Snapshot diff | `snapshot diff` | Highlights additions and removals between the two latest saved versions. |
| Encrypted profile | `profile export`, `profile restore` | Transfers personal settings using an encrypted archive and a separate key. |
| Inventory sync | `sync --dry-run` | Previews changes to package inventory. Live sync supports private GitHub and local Git remotes. |
| Rollback | `teardown --dry-run` | Previews how setup can be undone. Run `teardown` to apply. |
| Agent workflows | [AGENTS.md](AGENTS.md) | Gives Codex and Claude Code instructions for running these commands. |

**Optional GitHub profiles:** [GPTplugins](https://github.com/matheusmlopess/GPTplugins) provides the standalone GitHub CLI switcher (private repository). It works in any checkout. See the [integration and refresh guide](https://github.com/matheusmlopess/GPTplugins/blob/main/plugins/github-cli-token-switcher/docs/INTEGRATION.md).

## How to run

### 1. Install and check

Run as your normal user. Setup calls `sudo` for missing system packages. Supported package managers are APT, DNF, Pacman, and Zypper.

```bash
git clone https://github.com/matheusmlopess/wsl-setup ~/repo/wsl_setup
bash ~/repo/wsl_setup/wsl-setup install-cli
export PATH="$HOME/.local/bin:$PATH"

wsl-setup setup --dry-run
wsl-setup setup
wsl-setup check --shell-smoke
```

The export makes the launcher available in your current terminal. Open a new terminal after setup to use the updated shell configuration. Run `wsl-setup --help` or `wsl-setup <command> --help` to see available options.

### 2. Save and compare local versions

```bash
wsl-setup snapshot --dry-run
wsl-setup snapshot save
wsl-setup snapshot list
wsl-setup snapshot verify
# After changing settings and saving again:
wsl-setup snapshot diff
```

Versions live under `~/.local/state/wsl-setup/snapshots/`. The diff shows actual file contents. Use `wsl-setup snapshot diff --color always | less -R` to page through a colored diff.

### 3. Export and restore an encrypted profile

Install GnuPG as well as Git and Python 3. On the source machine, create the key once and export a fresh snapshot to an existing **private** Git checkout:

```bash
wsl-setup profile keygen
wsl-setup snapshot save
wsl-setup profile export ~/repo/wsl-setup-profile/profile.tar.gpg
git -C ~/repo/wsl-setup-profile add -- profile.tar.gpg
git -C ~/repo/wsl-setup-profile commit -m "Update encrypted workstation profile"
git -C ~/repo/wsl-setup-profile push
```

On the new machine, install the public tool, authenticate Git for the private repository, and transfer the key separately. Replace `YOUR_USER` and the key path, then preview:

```bash
chmod 600 /path/to/profile.key
wsl-setup profile restore \
  --repo https://github.com/YOUR_USER/wsl-setup-profile.git \
  --key /path/to/profile.key
```

Add `--apply` to the same command after reviewing the preview. Apply saves existing configuration before replacing files. If you already have the encrypted file locally, use `--archive /path/to/profile.tar.gpg` instead of `--repo`.

### 4. Preview inventory sync or rollback

```bash
wsl-setup sync --dry-run
wsl-setup teardown --dry-run
```

Sync requires a clean checkout on the remote base branch. Teardown preserves later edits and leaves system packages installed.

[Full usage guide](docs/usage.md) | [Agent instructions](AGENTS.md) | [Starter templates](templates/README.md)
