# WSL Setup usage guide

Bootstrap a Linux development environment on WSL or native Linux. Setup uses the host's package manager and installs optional development CLIs under the current user.

[Back to the project overview](../README.md)

## Quick start

```text
Public checkout --> ~/.local/bin/wsl-setup --> Setup --> Check
```

```bash
git clone https://github.com/matheusmlopess/wsl-setup ~/repo/wsl-setup
bash ~/repo/wsl-setup/wsl-setup install-cli
wsl-setup setup --dry-run
wsl-setup setup
wsl-setup check
```

The launcher installs a link in `~/.local/bin`. Run `wsl-setup` from any directory, including from inside a different Git repository. The command uses the checkout you installed it from. If your shell cannot find it, run `export PATH="$HOME/.local/bin:$PATH"` and add that line to your shell startup file for future terminals. Use `wsl-setup uninstall-cli` to remove the link before moving the checkout, then install it again from the new location. The launcher can be installed or removed independently of the environment setup.

Run setup as the account you want to configure. It uses `sudo` for missing system packages. Ubuntu and Debian use apt, Fedora and compatible distributions use dnf, Arch uses pacman, and openSUSE uses zypper. Package availability depends on the release and enabled repositories. Other package managers get a diagnostic. On Arch, keep the system current through your normal full upgrade workflow before installing packages. Setup uses the existing package databases.

## Setup and health checks

```text
Package manifests --> Setup --> System packages + user tools
                           |
                           +--> Original files saved for rollback

Check --> Package inventory + tool startup + shell PATH
```

`packages-desired.txt` is the system package manifest. Each row specifies the tool, whether it is required, and its package name for each manager. Setup stops on a required package failure. Optional failures print the affected package or CLI and allow setup to finish. Setup uses Node and npm already on PATH, and uses the configured distro repositories when they are missing. Setup enforces npm package engine requirements. If an optional npm tool fails, the installer reports the cause and setup shows the Node and npm versions it used.

Npm and pipx tools come from `npm-globals.txt` and `python-globals.txt`. Setup puts its installs in `~/.local/share/wsl-setup/tools` and adds the tool directory to the Bash and Zsh startup files. Restart your shell to load the updated path. Configure Claude CLI, Oh My Zsh, or NVM separately if you use them. Shell templates can use an existing Oh My Zsh or NVM install. Run `gh auth login` and set Git identity separately when needed.

By default, setup adds a PATH block to existing Bash and Zsh files and preserves existing Git and npm configuration. Use `--replace-shell-config` on an unmanaged shell file to install the repository template. Use `--set-shell` to make Zsh the login shell. Setup records the original file and the installed version under `~/.local/share/wsl-setup/files`. Rerunning it preserves subsequent local edits. Symlinks and other special files are skipped.

`bash check.sh` checks package inventory, runs bounded tool startup probes in a temporary home, and reports configuration drift and cached Git status. A required package or tool failure returns a nonzero exit status. Optional tool failures are reported separately. Use `bash check.sh --dry-run` to inspect inventory and PATH without running the CLI probes. Use `bash check.sh --shell-smoke` to load your Bash and Zsh interactive startup files and check the PATH each one produces. This last mode runs the commands in your startup files.

If you use the GitHub CLI token switcher, `gh auth status` checks the selected profile. Use the real GitHub CLI binary for native login and Git credential setup. To audit a directory of Git repositories, run `gh-token-switcher --all /repo`. It lists local repositories and checks GitHub access with the appropriate profile.

The [switcher integration and refresh guide](https://github.com/matheusmlopess/GPTplugins/blob/main/plugins/github-cli-token-switcher/docs/INTEGRATION.md) explains where to edit each project and how to refresh the installed commands. It lives in the private GPTplugins repository.

## Save local configuration versions

```text
Dotfiles + Claude + Codex --> Save --> Dated local version
                                         |
                                         +--> Verify checksums
                                         +--> Diff against previous version
```

```bash
wsl-setup snapshot --dry-run
wsl-setup snapshot save
wsl-setup snapshot list
wsl-setup snapshot verify
wsl-setup snapshot diff
```

Each save creates a dated directory under `~/.local/state/wsl-setup/snapshots/`. The `home/` directory inside it mirrors the original paths. The manifest records SHA-256 checksums and original file modes. `verify` checks the newest version by default or accepts a version from `list`.

`wsl-setup snapshot diff` compares the two newest saved versions. It highlights additions in green and removals in red in a terminal. Use `--color always` to keep colors when piping to a pager such as `less -R`, or `--color never` for plain text. The diff displays changed file contents, which may contain sensitive text.

The snapshot includes Bash and Zsh startup files, Git and npm configuration, Claude settings and instructions, Claude project memory Markdown, and Codex configuration, instructions, rules and memory Markdown. It skips symlinks, dedicated credential files, session transcripts and caches. Configuration and memory can still contain sensitive text. Copies are private plaintext stored locally with user-only permissions. The Git sync command has its own scope and does not publish these snapshots. Save again whenever you want another version.

## Reuse a private profile on a new instance

```text
Source machine:      Save snapshot --> Encrypt --> Private Git repo
New machine:         Clone tool --> Read private repo --> Preview --> Apply
Separate key:       ------------------------------------^
```

The public repository holds the setup code and generic templates. Keep your personal files in a separate private Git repository as one encrypted archive. You need Git, Python 3 and GnuPG for the profile commands.

Create a key once on the source machine. Keep a secure copy outside Git so you can use it on a new instance.

```bash
wsl-setup profile keygen
wsl-setup snapshot save
wsl-setup profile export ~/repo/wsl-setup-profile/profile.tar.gpg
git -C ~/repo/wsl-setup-profile add profile.tar.gpg
git -C ~/repo/wsl-setup-profile commit -m "Update encrypted workstation profile"
git -C ~/repo/wsl-setup-profile push
```

On a new instance, clone and install the public tool using the quick start above. Sign in to GitHub and configure git credentials with `gh auth login` and `gh auth setup-git` if needed. Transfer the key separately, set its mode to `600`, then preview and apply the private profile:

```bash
wsl-setup profile restore --repo https://github.com/YOUR_USER/wsl-setup-profile.git --key /path/to/profile.key
wsl-setup profile restore --repo https://github.com/YOUR_USER/wsl-setup-profile.git --key /path/to/profile.key --apply
```

The preview decrypts in a private temporary directory and lists affected paths. Apply verifies file checksums, saves a local version of existing configuration before replacements, and leaves unrelated files alone. Restart the shell and CLI sessions afterward. GitHub and assistant account authentication can be set up separately. If the private repository is already cloned, use `--archive /path/to/profile.tar.gpg` in place of `--repo`.

## Separate environments

```text
This machine --env export NAME--> envs/NAME/profile.tar.gpg (key NAME)
envs/A + envs/B --env merge A B --into C--> envs/C
envs/NAME --env apply NAME--> this machine (append or replace)
```

Name the machine once and create its key. The key never goes into Git; copy it out of band to any machine that should read this environment.

```bash
wsl-setup env init personal --repo-dir ~/repo/wsl-setup-profile
wsl-setup env keygen personal
wsl-setup env export personal            # preview
wsl-setup env export personal --apply    # writes envs/personal/profile.tar.gpg
```

Compare before changing anything. `@local` is the live machine:

```bash
wsl-setup env list
wsl-setup env diff enterprise personal
wsl-setup env diff enterprise @local
```

Build a lab that has everything both environments have, or update one from another. Each needs the keys of the environments it reads and writes:

```bash
wsl-setup env keygen aggregated
wsl-setup env merge enterprise personal --into aggregated           # preview
wsl-setup env merge enterprise personal --into aggregated --apply
wsl-setup env merge personal --into enterprise --key enterprise=/path/to/enterprise.key
```

Bring an environment onto this machine. `append` (default) keeps every local line and value, adds what is missing in a marked block, and lists conflicts. `replace` overwrites files like `profile restore`. Both save a snapshot before writing.

```bash
wsl-setup env apply enterprise
wsl-setup env apply enterprise --apply
wsl-setup env apply enterprise --prefer enterprise --apply   # enterprise values win conflicts
wsl-setup setup --dry-run                                    # tools added by the overlay
```

Boundary rules live in `~/.config/wsl-setup/env.json`:

```json
{
  "this": "personal",
  "profile_repo": "/home/me/repo/wsl-setup-profile",
  "private_memory": {"personal": ["*-repo-personal", "*-repo-personal-*"]},
  "blocked_origins": {"personal": ["enterprise"]}
}
```

`private_memory` keeps a project's Claude memory (matched on its `~/.claude/projects` folder name) inside the owning environment. The defaults only cover projects under a `personal/` folder. If yours sit directly in `~/repo`, add each private project by name, such as `"*-repo-budget"` and `"*-repo-budget-*"`. `blocked_origins` keeps memory that came from the listed environments out of the key's environment. Files written by `env apply` remember their origin in `~/.config/wsl-setup/origins.json`, so a later export keeps the rule.

Per-environment packages go in `~/.config/wsl-setup/inventory/{packages-desired,npm-globals,python-globals}.txt`, in the same format as the base lists in this repository.

## Git inventory sync

```text
Local inventory --> Preview changes --> Approved private/local remote
```

Use `wsl-setup sync --dry-run` to preview inventory drift. Live Git sync requires a verified private GitHub target or a local Git remote. For personal backups to GitHub, use the encrypted profile workflow above. Sync uses the remote default branch when cached and accepts `SYNC_REMOTE_NAME` and `SYNC_BASE_BRANCH` overrides.

## Teardown

```text
Setup record --> Compare with current files --> Restore untouched files
                                          +--> Preserve local edits
```

```bash
wsl-setup teardown --dry-run
wsl-setup teardown
```

Teardown restores files that still match the version installed by setup, preserves later edits, and archives the rollback records under `~/.local/share/wsl-setup/backups`. It restores the previously recorded shell if the login shell still matches the one setup chose. It removes tools installed in the project tool directory and leaves system packages for manual package manager review. For installs made before ownership records existed, review the legacy dotfile backups in `~/.config/dotfile-backups`.

## Verification

```text
Containers --> Setup --> Rerun --> Check --> Teardown
Local Git ---> Preview --> Publish fixture --> Verify scope and secret gate
WSL2 --------> Fresh Bash and Zsh --> Check fixture CLI
```

Run `bash tests/container-smoke.sh` to exercise install, rerun, shell startup, and teardown on all four distro images using Docker. Pass one of the image names from the workflow to run a single case. `bash tests/sync-smoke.sh` uses a local Git remote. `bash tests/env-smoke.sh` runs two fixture machines through export, diff, merge, apply, boundary rules, the package overlay and the legacy profile file. On WSL2, `bash tests/smoke.sh wsl` checks Bash and Zsh startup using a temporary home and a fixture CLI.

## Agent-assisted setup

```text
User request --> Codex or Claude Code --> AGENTS.md --> wsl-setup command
```

Open a harness CLI such as Codex in this checkout. It can use [AGENTS.md](../AGENTS.md) to perform check, setup, snapshots, encrypted profile transfer, and teardown when you ask. Claude Code uses the same guidance via [CLAUDE.md](../CLAUDE.md). Project starter templates are documented separately in [templates](../templates/README.md).
