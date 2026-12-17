# How WSL Setup works

WSL Setup is a command you run on a WSL or Linux machine. It installs tools, checks the environment, and helps you keep and reuse personal configuration. The public checkout holds the code. Your snapshots and restore records live under your home directory.

## 1. From a command to the checkout

```text
 Any folder
     |
     v
 [ wsl-setup <command> ]
     |
     v
 [ ~/.local/bin/wsl-setup ]
     |
     |  launcher points to the installed checkout
     v
 [ WSL Setup checkout ]
     |
     +--> setup / check / sync / teardown
     +--> snapshot / profile / env
```

Run `bash /path/to/wsl-setup/wsl-setup install-cli` once to install the launcher for your account. Put `~/.local/bin` on PATH. Updating that checkout updates the code reached by the launcher. If you move the checkout, reinstall the launcher from the new location.

```bash
command -v wsl-setup
wsl-setup --help
```

## 2. Install or rerun setup

```text
 [ setup --dry-run ] --> Show planned package and file changes

 [ setup ] --> Detect package manager --> Read base lists + local overlay
                                                  |
                       +--------------------------+-------------+
                       |                          |             |
                       v                          v             v
                System packages              User CLI tools   Shell setup
                apt / dnf / pacman / zypper    npm / pipx       |
                                                               v
                                                Save original file and
                                                record installed version
```

Run setup as your regular user. It uses `sudo` for missing system packages and installs npm and pipx tools in the account's tool directory. Required package failures stop setup. Optional tool failures are reported and setup continues.

Setup adds the needed PATH entries to existing Bash and Zsh files and preserves existing Git and npm configuration. On a rerun it uses the setup records to preserve later edits. Changing the login shell is an explicit `--set-shell` option.

```bash
wsl-setup setup --dry-run
wsl-setup setup
```

## 3. Check the environment

```text
 [ check ]
     |
     +--> Package inventory and missing packages (base + local overlay)
     +--> Bounded tool startup probes
     +--> GitHub CLI auth status, when gh is available
     +--> Managed file and cached Git status
     |
     +--> --shell-smoke --> Start fresh interactive Bash and Zsh
                               |
                               +--> Check the PATH each shell produces
```

`check --dry-run` reports inventory and PATH without executing the CLI version probes. `check --shell-smoke` loads your actual startup files, so commands in those files run. A required failure gives a nonzero exit status. Optional failures are shown separately. A tool startup check confirms that the CLI can start.

```bash
wsl-setup check
wsl-setup check --shell-smoke
```

## 4. Save, compare, and verify local snapshots

```text
 Selected dotfiles + Claude settings/memory + Codex config/memory
                                |
                                v
                           snapshot save
                                |
                                v
                       Dated local snapshot
                        /                  \
                       v                    v
              home/ mirrors paths       manifest.json
                                       records checksums

 Previous saved version + latest saved version --> snapshot diff
 Latest saved version + saved checksums --------> snapshot verify
```

Snapshots live under `~/.local/state/wsl-setup/snapshots/`. Save again after changing configuration to create another version. Diff shows actual changed file contents, including potentially sensitive settings or memory text. Dedicated authentication files, session transcripts, and caches are excluded from the selection. These local copies are private plaintext.

```bash
wsl-setup snapshot --dry-run
wsl-setup snapshot save
wsl-setup snapshot list
wsl-setup snapshot verify
# After saving a second version:
wsl-setup snapshot diff --color always | less -R
```

## 5. Reuse your configuration on another machine

```text
Source machine
  Snapshot --> profile export --> Encrypted archive --> Private Git repo
                    ^
                    |
               Separate key

New machine
  Public repo --> Install tool
                       |
  Private archive ---->+--> Preview restore --> Review --> Apply restore
  Separate key ------->+                                     |
                                                             v
                                           Back up existing affected files
                                           and write verified profile files
```

A profile is an encrypted copy of the latest saved snapshot. Create the key once with `wsl-setup profile keygen` and transfer it separately. Keep the key and plaintext snapshots outside Git. New instances install the public tool and use GnuPG to read the archive. Sign in to GitHub and the assistant CLIs separately when needed.

```bash
# Source machine: export into an existing private repo checkout
wsl-setup snapshot save
wsl-setup profile export ~/repo/wsl-setup-profile/profile.tar.gpg

# New machine: preview the files that would change
wsl-setup profile restore \
  --repo https://github.com/YOUR_USER/wsl-setup-profile.git \
  --key /path/to/profile.key
```

Add `--apply` after reviewing the preview. If you already have the encrypted archive locally, use `--archive /path/to/profile.tar.gpg` instead of `--repo`. See the [full transfer walkthrough](usage.md#reuse-a-private-profile-on-a-new-instance).

## 6. Save, compare, and combine named environments

```text
 Enterprise machine + enterprise key --> env export --> envs/enterprise/profile.tar.gpg
 Personal machine   + personal key   --> env export --> envs/personal/profile.tar.gpg
                                                              (private checkout)

 Enterprise archive + personal archive
                    |
                    +--> env diff   --> Changed paths and package differences
                    |
                    +--> env merge  --> Preview additions, conflicts, and skips
                                             |
                                          --apply
                                             v
                                    envs/aggregated/profile.tar.gpg
                                    (encrypted with aggregated key)
```

On each source machine, use `env init` to record its name and private checkout. Use `env keygen NAME` once per environment and copy keys separately to the machines that need them. `env export` previews a capture of the live machine. With `--apply`, it saves a local snapshot and writes the encrypted archive to the private checkout. Publish the encrypted archive through the private Git repository when you want to share it between machines.

```bash
wsl-setup env init personal --repo-dir ~/repo/wsl-setup-profile
wsl-setup env keygen personal
wsl-setup env export personal
wsl-setup env export personal --apply
```

On a machine with both archives and their keys, compare them or use `@local` to compare with the live machine. To build a combined lab, create the destination key once and preview the merge before writing the destination archive.

```bash
wsl-setup env list
wsl-setup env diff enterprise personal
wsl-setup env diff enterprise @local
wsl-setup env keygen aggregated
wsl-setup env merge enterprise personal --into aggregated
wsl-setup env merge enterprise personal --into aggregated --apply
```

## 7. Bring another environment onto this machine

```text
 Source archive + source key
              |
              v
 env apply --> Filter by boundary rules --> Preview changes and conflicts
                                                      |
                                                   --apply
                                                      v
                                            Save a local snapshot
                                                      |
                                        +-------------+-------------+
                                        v                           v
                               Write changed files        Write local overlay
                                                                    |
                                                                    v
 Public base package lists -------------------------------> setup / check
```

Clone or update the private checkout, initialize this machine's name, and supply the source key. Append mode adds missing settings and keeps local values on conflicts by default. `--prefer NAME` gives the chosen source precedence on conflicts. `--mode replace` overwrites matching files and overlay lists from the archive. The boundary rules in `env.json` control which Claude memory can cross between environments.

```bash
wsl-setup env apply enterprise
wsl-setup env apply enterprise --apply
wsl-setup setup --dry-run
```

The package overlay lives under `~/.config/wsl-setup/inventory/` by default. It travels with the named archive. `setup` and `check` read it with the public base lists. See [environment setup and boundary rules](usage.md#separate-environments) for more details and the [manual scenarios](user-tests/README.md) for test walkthroughs.

## 8. Preview or publish inventory sync

```text
 [ sync ]
     |
     +--> Check clean checkout and matching base branch
     |
     +--> Compare package inventory
     |      +--> Include shell files only with explicit opt-in
     |
     +--> Scan proposed changes for secret-like text
     |
     +--> --dry-run --> Show changes using cached Git state
     |
     +--> Live sync --> Verify private or local destination
                         |
                         v
                   Push a snapshot branch
                         |
                         +--> Attempt a PR when GitHub CLI is ready
```

Inventory sync normally compares base packages only. Live publishing requires a private GitHub remote or a local Git remote and Git push access. Use an encrypted profile or named environment archive for sending personal configuration to a private repository.

```bash
wsl-setup sync --dry-run
wsl-setup sync --dry-run --include-shell-config
```

## 9. Preview or unwind setup

```text
 [ teardown --dry-run ] --> Show actions before applying

 [ teardown ] --> Read setup records --> Compare each managed file
                                                /            \
                                      still matches          later edit
                                           |                     |
                                           v                     v
                                  Restore original or        Preserve file
                                  remove setup-created file   and its backup
                                                |
                                                v
                                    Archive rollback records
                                    Remove project-owned tools
```

Teardown restores the prior login shell only when the current one still matches the recorded setup choice. It leaves system packages installed. Backups stay under `~/.local/share/wsl-setup/backups/`. Reverting an encrypted profile restore is a separate recovery task using the snapshot saved before restore.

```bash
wsl-setup teardown --dry-run
wsl-setup teardown
```

## 10. Agents and the optional GitHub switcher

```text
 User request --> Codex or Claude Code --> AGENTS.md --> wsl-setup
                                                            |
                                                            v
                                                         plain gh
                                                            |
                         +----------------------------------+------+
                         |                                         |
                 Standard GitHub CLI                     Optional gh shim
                 Uses its saved login                    Routes one profile
```

[Agent instructions](../AGENTS.md) map user requests to the same commands you run in a terminal. WSL Setup works with ordinary GitHub CLI authentication. If you install the separate [GitHub CLI token switcher](https://github.com/matheusmlopess/GPTplugins), WSL Setup uses it through plain `gh`. The switcher owns profile selection and works from other repositories as well.

[Project overview](../README.md) | [Full usage guide](usage.md)
