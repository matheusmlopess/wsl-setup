# Appendix F. Snapshots vs profiles vs environments vs sync

<!-- version: 1.0.0 -->
[Index](../README.md) · used in steps 2.x, 3.x, 7.4

## Definition

Four ways to move configuration: a **snapshot** is a local dated copy, a **profile** is the newest snapshot encrypted into one slot, an **environment** is a named encrypted archive with its own key, and **sync** publishes the package inventory to the tool's own repository.

## Where it fits

Files 2, 3, 4–6 and 7.4 test them in that order. Choosing the right one is mostly about who may read the result.

| | `snapshot` | `profile` (single slot) | `env` (named) | `sync` |
|---|---|---|---|---|
| What | dotfiles + Claude/Codex settings and memory | the newest snapshot | a machine or a merge of environments, plus its package overlay | package inventory (and shell files only with `--include-shell-config`) |
| Where | `~/.local/state/wsl-setup/snapshots/<time>/` | `<private repo>/profile.tar.gpg` | `<private repo>/envs/<name>/profile.tar.gpg` | a branch in the **wsl-setup** repo (public) |
| Encrypted | no (folder mode 700) | yes, one key | yes, one key per environment | no |
| Leaves the machine | never | when you push | when you push | when it pushes |
| Restore | by hand (`cp`) | `profile restore` (replaces files) | `env apply` (append or replace) | `setup` from the checkout |
| Boundaries | none needed (local) | **none** (F-7) | yes (Appendix D) | not applicable (packages only) |

## How they connect

```text
           snapshot save ───────────────┐
 machine ─────────────────────► snapshots/ (local history, diff, verify)
    │                                   │
    │                                   └─► profile export ─► profile.tar.gpg (one slot)
    │
    ├─► env export NAME ──► (snapshot saved first) ──► envs/NAME/
    ├─► env apply NAME  ──► (snapshot saved first) ──► files written
    │
    └─► sync ──► packages.txt on a sync/* branch of the public tool repo
```

Every `env` command that writes your files first saves a snapshot: snapshots are the undo history (step 6.7).

## Which one to use

| Situation | Use |
|---|---|
| "What did I change in my dotfiles this week?" | `snapshot save` now and then; `snapshot diff` |
| A second personal machine, identical to the first | `env apply personal --mode replace` |
| Keep work and personal separate, share some things | `env` with boundaries |
| Tell the public tool repo which packages exist | `sync` (base lists only, never the overlay) |
| The enterprise machine, until it is upgraded | `profile export/restore` as before; `env` reads its file as `enterprise` |

## Common mistakes

- **Thinking snapshots are a backup.** They are on the same disk. The encrypted archives are the backup, once
  pushed.
- **Using `profile restore` to port between environments.** It replaces whole files and ignores boundaries.
- **Pasting `snapshot diff` output.** It shows real contents, which may include tokens.
