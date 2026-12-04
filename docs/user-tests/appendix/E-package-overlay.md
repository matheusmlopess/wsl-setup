# Appendix E. Base package lists and per-environment overlays

<!-- version: 1.0.0 -->
[Index](../README.md) · used in steps 1.3, 1.5, 6.3, 7.x

## Definition

The **base lists** are the package and tool lists in the public wsl-setup checkout, shared by every machine. An **overlay** is a private, per-machine addition to them in `~/.config/wsl-setup/inventory/`, carried between machines inside the environment's archive.

## Where it fits

`setup`, `check` and the fresh-shell health probe read base + overlay (steps 1.3, 1.5, 7.1–7.3); `sync` reads the base only (7.4); `env` moves and merges overlays (6.3).

## Two layers

```text
PUBLIC wsl-setup checkout (shared by every machine)      PRIVATE, per machine / environment
──────────────────────────────────────────────────      ──────────────────────────────────────────
packages-desired.txt   curl git zsh jq rg python …       ~/.config/wsl-setup/inventory/packages-desired.txt
npm-globals.txt        mermaid-cli, codex                ~/.config/wsl-setup/inventory/npm-globals.txt
python-globals.txt     bandit, pip-audit, safety         ~/.config/wsl-setup/inventory/python-globals.txt
            │                                                       │
            └──────────────── manifest_lines FILE ──────────────────┘
                                   │  base first, then overlay, comments and
                                   │  duplicates removed (first entry wins)
                                   ▼
                   setup (installs)   check (probes)   lib/health.sh (fresh shells)

sync  ───► reads the BASE lists only ───► may publish to the public repo
env   ───► carries the OVERLAY inside each encrypted archive (inventory/*.txt)
```

The public lists are what *every* machine should have. A tool only one environment needs (a corporate CLI, a
personal toy) goes in that machine's overlay. The overlay travels with the environment (encrypted), so `env apply`
can bring it to another machine, and `setup` then installs it.

## Formats (same as the base lists)

```text
# npm-globals.txt / python-globals.txt: package[:command-to-check]
@google/gemini-cli:gemini
maturin

# packages-desired.txt: tier feature apt dnf pacman zypper
optional   kubectl   kubectl   kubectl   kubectl   kubectl
```

Duplicates are matched on the package (tools) or the feature (system packages). If a package is in both layers, the
base entry is used.

## Merging overlays

`env merge` and `env apply` add entries the target lacks, in a `from NAME` block (step 6.3):

```text
@google/gemini-cli:gemini

# >>> wsl-setup merge: from enterprise >>>
corp-cli:corp
# <<< wsl-setup merge: from enterprise <<<
```

The block markers are comments, so `manifest_lines` ignores them.

## Scenarios

| You want to… | Do |
|---|---|
| Add a tool for this machine only | append it to `~/.config/wsl-setup/inventory/<list>.txt`, `wsl-setup setup`, then `env export <this> --apply` |
| Add a tool for every machine | add it to the public list in the checkout and commit |
| Move a tool from public to one environment | delete it from the public list, add it to the overlay (done on 2026-12-03 for two tools) |
| See what a machine would install | `wsl-setup setup --dry-run` |

## Common mistakes

- **Editing the overlay and forgetting to export.** Other machines get the change only through the archive.
- **Putting private names in the public list.** Anything in the checkout is published with the next commit and
  pushed by `sync`.
- **A failing optional package.** An overlay tool that doesn't exist (like the sandbox's `corp-cli`) makes `setup`
  print an optional failure and continue; `check` reports it as `OPTIONAL`, never `REQUIRED`.
