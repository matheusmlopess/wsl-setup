# User tests: environments, profiles and the GitHub token switcher

<!-- version: 1.1.0 -->
A hands-on acceptance pass over everything added on 2026-12-03, one file per area. Each step gives the command, the real
output from a rehearsal on 2026-12-03, what to check, and what to do if it differs. Tick the results table below as you
go and tell Claude which rows failed.

Rehearsed on: Ubuntu 24.04 on WSL2, Python 3.12.3, GnuPG 2.4.4, gh 2.88.1, Claude Code 2.1.335, codex-cli 0.162.1.
Code under test: `wsl-setup` at `269a236` plus the uncommitted `env` work, `GPTplugins` at `56a4f22` plus the
uncommitted Claude Code port.

**Safety:** files 00–09 happen in `~/uat-wsl`, a throwaway folder outside `~/repo`. Two fake machines (`personal` and
`enterprise`) are just folders used as `HOME`, so your real dotfiles, Claude settings, keys and GitHub login are never
read or written. The token switcher uses **fake tokens**; GitHub answers 401, which is the expected result. Only
[10. Real machine](10-real-machine.md) touches your real setup, and every step there starts with a preview. Paths in
example output are shortened to `~/uat-wsl`.

## Vocabulary

| Term | Meaning here |
|---|---|
| **environment** | A named set of configuration (dotfiles, Claude/Codex settings and memory, package overlay) kept as one encrypted archive: `enterprise`, `personal`, `aggregated`. |
| **this machine** | The environment name the current machine exports under (`"this"` in `~/.config/wsl-setup/env.json`). |
| **aggregated lab** | The environment built by merging the others: everything either has, minus what the boundaries hold back. |
| **key** | A random file (mode 600) that encrypts one environment: `~/.local/state/wsl-setup/keys/<name>.key`. Without it the archive can't be opened. |
| **archive** | `envs/<name>/profile.tar.gpg` in the private profile repo: an encrypted tar with the files and a `manifest.json`. |
| **manifest** | The list inside an archive: each file's path, checksum and origin (Appendix B). |
| **origin** | The environment a file first came from; the boundary rules use it. |
| **boundary** | A rule that keeps some files from moving between environments, e.g. personal memory never leaves `personal` (Appendix D). |
| **base list / overlay** | The package lists in the public wsl-setup repo, shared by every machine / private per-environment additions in `~/.config/wsl-setup/inventory/` (Appendix E). |
| **merge block** | The `# >>> wsl-setup merge: from NAME >>>` … `<<<` section that holds what one source added to a file. Rerunning replaces it in place. |
| **conflict** | The same setting with different values on both sides (a variable, an alias, a git key, a JSON value). The target keeps its value unless you pass `--prefer`. |
| **apply (append / replace)** | Write an environment onto this machine: merge into your files / overwrite them with the environment's copy. |
| **snapshot** | A dated local copy of your configuration, taken before every write; your undo history. |
| **profile (single slot)** | The older one-archive feature (`profile export/restore`, root `profile.tar.gpg`). Not the same as the token switcher's GitHub *profiles*. |
| **legacy file** | That root `profile.tar.gpg`; `env` reads it as `enterprise`. |
| **sync** | Publishes the package inventory to the public wsl-setup repo (never the overlay). |
| **shim (token switcher)** | `~/.local/bin/gh`, a stand-in placed before the real GitHub CLI on `PATH` that runs `gh` with the chosen GitHub profile's token (Appendix G). |
| **fake machine / `as_p`, `as_e`** | The two sandbox home folders from 0.2 / helpers that run wsl-setup as the personal or enterprise machine. |
| **plugin / skill / marketplace** | An installable agent extension / the instructions it gives the agent / the catalog it is installed from (Appendix H). |

## Order

| # | File | What you test | Time |
|---|---|---|---|
| 0 | [00-setup.md](00-setup.md) | sandbox, two fake machines, helper functions | 5 min |
| 1 | [01-install-and-health.md](01-install-and-health.md) | help, `install-cli`, `setup`, `check`, teardown preview | 10 min |
| 2 | [02-snapshots.md](02-snapshots.md) | save, list, verify, diff, tamper detection | 5 min |
| 3 | [03-single-profile.md](03-single-profile.md) | the original `profile keygen/export/restore` and its errors | 5 min |
| 4 | [04-environments.md](04-environments.md) | `env init/keygen/export/list/diff`, the export guard | 10 min |
| 5 | [05-merge-aggregated.md](05-merge-aggregated.md) | build the aggregated lab, conflicts, reruns, `--prefer` | 10 min |
| 6 | [06-apply-and-port.md](06-apply-and-port.md) | bring an environment onto a machine, append vs replace, rollback | 10 min |
| 7 | [07-package-overlay-and-sync.md](07-package-overlay-and-sync.md) | per-environment packages, what `sync` publishes, automated tests | 5 min |
| 8 | [08-token-switcher.md](08-token-switcher.md) | install, setup, routing, blocks, fail-closed, backends, rotation, audit | 20 min |
| 9 | [09-agent-plugins.md](09-agent-plugins.md) | Claude Code and Codex plugin install, manifest checks, the skill | 10 min |
| 10 | [10-real-machine.md](10-real-machine.md) | your real personal machine, the enterprise key, commit decisions; clean up | 20 min |

## Appendix: the concepts in more depth

Each has a definition, ASCII diagrams, a worked example from `~/uat-wsl`, scenarios and common mistakes.

| | Concept | Read with |
|---|---|---|
| [A](appendix/A-environments-and-keys.md) | Environments, machines, keys, the profile repository | 4.x, 10.x |
| [B](appendix/B-archives-and-manifests.md) | What is inside an archive: manifest v2, origins, the legacy file | 3.x, 4.4, 10.3 |
| [C](appendix/C-merge-rules.md) | Append-only merges: blocks, settings, JSON, memory, conflicts, `--prefer` | 5.x, 6.x |
| [D](appendix/D-boundaries-and-origins.md) | What may cross between environments and why | 4.4, 5.5, 6.2, 6.6 |
| [E](appendix/E-package-overlay.md) | Base package lists vs per-environment overlays | 6.3, 7.x |
| [F](appendix/F-snapshots-profiles-sync.md) | Snapshots vs profiles vs environments vs sync | 2.x, 3.x, 7.4 |
| [G](appendix/G-token-switcher.md) | The `gh` shim, profiles, backends, fail-closed | 8.x |
| [H](appendix/H-agent-plugins.md) | One plugin folder, two harnesses (Claude Code and Codex) | 9.x |

## What it covers

| Area | Code | File |
|---|---|---|
| CLI, setup, health, teardown | `wsl-setup`, `setup.sh`, `check.sh`, `lib/health.sh`, `teardown.sh` | 01 |
| Snapshots | `lib/snapshot.py` | 02 |
| Single-slot profile | `lib/profile.py` | 03 |
| Named environments | `lib/env.py` | 04, 05, 06, 10 |
| Merge engine | `lib/merge.py` | 05, 06 |
| Package overlay | `lib/common.sh` (`manifest_lines`), `lib/health.sh` | 06, 07 |
| Inventory sync | `sync.sh` | 07 |
| Automated tests | `tests/env-smoke.sh`, `tests/sync-smoke.sh`, GPTplugins `tests/verify.sh` | 07, 09 |
| Token switcher | GPTplugins `scripts/gh-token-switcher.sh`, `repo-audit.py` | 08, 10 |
| Plugin packaging | GPTplugins `.claude-plugin/`, `.codex-plugin/`, both marketplaces | 09 |

## Results

| # | Result (✅ / ❌ + note) | # | Result | # | Result |
|---|---|---|---|---|---|
| 0.1 |  | 4.8 |  | 8.6 |  |
| 0.2 |  | 4.9 |  | 8.7 |  |
| 0.3 |  | 5.1 |  | 8.8 |  |
| 1.1 |  | 5.2 |  | 8.9 |  |
| 1.2 |  | 5.3 |  | 8.10 |  |
| 1.3 |  | 5.4 |  | 8.11 |  |
| 1.4 |  | 5.5 |  | 8.12 |  |
| 1.5 |  | 5.6 |  | 8.13 |  |
| 1.6 |  | 5.7 |  | 8.14 |  |
| 2.1 |  | 6.1 |  | 8.15 |  |
| 2.2 |  | 6.2 |  | 9.1 |  |
| 2.3 |  | 6.3 |  | 9.2 |  |
| 2.4 |  | 6.4 |  | 9.3 |  |
| 2.5 |  | 6.5 |  | 9.4 |  |
| 3.1 |  | 6.6 |  | 9.5 *(opt.)* |  |
| 3.2 |  | 6.7 |  | 10.1 |  |
| 3.3 |  | 7.1 |  | 10.2 |  |
| 3.4 |  | 7.2 |  | 10.3 |  |
| 3.5 |  | 7.3 |  | 10.4 |  |
| 4.1 |  | 7.4 |  | 10.5 |  |
| 4.2 |  | 7.5 |  | 10.6 |  |
| 4.3 |  | 8.1 |  | 10.7 |  |
| 4.4 |  | 8.2 |  | 10.8 |  |
| 4.5 |  | 8.3 |  | 10.9 |  |
| 4.6 |  | 8.4 |  |  |  |
| 4.7 |  | 8.5 |  |  |  |

## Findings from the rehearsal

Fixed means fixed in the uncommitted working tree before these docs were written; the outputs below show the fixed
behavior.

| Id | Where | What | Status |
|---|---|---|---|
| F-1 | `env export` | On the personal machine, `env export enterprise` was accepted, and the legacy `profile.key` was used as the enterprise key: one command would have replaced the enterprise lab with personal settings | **fixed**: export refuses another environment's name (step 4.5) and the legacy key is only used for reading |
| F-2 | `env merge` | rerunning a merge was not byte-identical: blocks from two sources swapped places, and a leading blank line moved in and out of the block | **fixed**: blocks are replaced in place and edge blank lines trimmed (step 5.3) |
| F-3 | `lib/merge.py` | lines that exist only in the source were reported as conflicts whenever the other side had different lines at the same position, so the personal `PATH` line never reached the aggregated `.bashrc` | **fixed**: a conflict is now the same setting (variable, alias, Git key) with a different value (Appendix C) |
| F-4 | `env apply --mode replace` | the preview labelled overwritten files `Append` | **fixed**: `Replace … (with enterprise's copy)` (step 6.5) |
| F-5 | `env keygen` twice | raw `[Errno 17] File exists` | **fixed**: `A key for personal already exists … It was kept.` |
| F-6 | `profile restore`, `env *` with a wrong key | the error prints the full `gpg` command line instead of one line such as "the key does not open this archive" | open (step 3.5) |
| F-7 | `profile restore` | the single-slot restore has no boundary rules, so restoring a personal export on the enterprise machine would bring personal memory along | open; use `env apply` (Appendix D) |
| F-8 | `env apply --apply` | a snapshot is saved first, but there is no command to put it back | open; roll back by hand (step 6.7) |
| F-9 | `sync` | refuses to run while the checkout has uncommitted changes, so "overlay never published" can only be checked live after committing | expected; step 7.4 checks the code and the fixture test |
| F-10 | a `~/.bashrc` ending in `exec zsh` | `check --shell-smoke` reports `bash exited before running its probes`; the check is right, the line is the cause | user config (step 10.1) |
| F-11 | a `~/.gitconfig` with `helper = !/usr/bin/gh auth git-credential` | Git calls the real `gh` directly, bypasses the switcher, and fails after the native logout; the shim can't serve Git (it blocks `gh auth git-credential`) | user config: use Git Credential Manager (step 10.7) |
