# Appendix D. Boundaries: what may cross between environments

<!-- version: 1.0.0 -->
[Index](../README.md) · used in steps 3.3, 4.4, 5.1, 5.5, 6.1, 6.6, 10.5

## Definition

A **boundary** is a rule that holds certain files back when configuration moves from one environment to another. Here the rules cover AI-assistant memory only, and decide by project name (`private_memory`) or by where a file came from (`blocked_origins`). An **origin** is the environment a file first came from.

## Where it fits

The filter runs inside `env export`, `env merge` and `env apply`, which is where the `Skip … (boundary policy)` lines in files 4–6 come from. It does not run in `profile restore` (finding F-7) or `snapshot`.

## The rules you chose

1. Claude memory of **personal projects** (`~/repo/personal/...`) stays in `personal` and never reaches
   `enterprise` or `aggregated`.
2. Memory that **came from enterprise** never enters `personal`.
3. Everything else may go into `aggregated`.

They are stored per machine in `~/.config/wsl-setup/env.json`:

```json
{
  "private_memory":  {"personal": ["*-repo-personal", "*-repo-personal-*"]},
  "blocked_origins": {"personal": ["enterprise"]}
}
```

| Key | Reads as | Matches on |
|---|---|---|
| `private_memory.OWNER` | memory of projects matching these patterns may only be in OWNER | the folder name under `~/.claude/projects/` |
| `blocked_origins.TARGET` | memory whose origin is listed never enters TARGET | the file's `origin` (Appendix B) |

Claude Code names a project's folder after its path, with `/` replaced by `-`: `~/repo/personal/budget` becomes
`-home-<you>-repo-personal-budget`. Hence `*-repo-personal-*`. A private project that sits directly in `~/repo`
doesn't match it: add `*-repo-budget` and `*-repo-budget-*` for `~/repo/budget`.

## Where the rules run

```text
               ┌─────────────── boundary(env, target) ───────────────┐
  export NAME ─┤ machine files  → filtered for NAME → archive NAME   │
  merge → T   ─┤ each source and T → filtered for T → archive T      │
  apply NAME  ─┤ archive NAME → filtered for THIS machine → files    │
               └─────────────────────────────────────────────────────┘
```

The filter runs on **every** path that writes, so a file can't slip through by taking a detour
(personal → aggregated → enterprise).

## Only memory is filtered

The rules cover `.claude/projects/*/memory/**` and `.codex/memories/**`. Dotfiles, settings and package lists always
cross, because the merge rules keep them from overwriting anything. If a dotfile holds something private (a token in
`.bashrc`), it **will** travel. Keep secrets out of dotfiles: source them from a file that wsl-setup never reads,
e.g. `[ -f ~/.secrets.env ] && . ~/.secrets.env`.

## Origins

Each file in a format-2 archive records the environment it first came from. When `env apply` creates a file from
another environment, the machine remembers its origin in `~/.config/wsl-setup/origins.json` (step 6.6), and the next
`env export` writes that origin into the archive. Without this, a corp memory file applied to some machine and then
exported would look like it belonged to that machine.

```text
enterprise: vpn.md (origin enterprise)
   └─ merge → aggregated: vpn.md (origin enterprise)
        └─ apply on a lab machine: vpn.md written, origins.json: vpn.md → enterprise
             └─ export lab: vpn.md (origin enterprise)   ← still blocked from personal
```

## Worked example (sandbox)

| File | personal | enterprise | aggregated | Why |
|---|---|---|---|---|
| `…-repo-personal-budget/memory/budget.md` | ✅ | ❌ | ❌ | rule 1 |
| `…-repo-tooling-notes/memory/tools.md` | ✅ | ✅ (via aggregated, 6.6) | ✅ | not private |
| `…-repo-corp-api/memory/vpn.md` | ❌ (Skip in 6.1) | ✅ | ✅ | rule 2 |

## Adjusting the rules

Edit `env.json` on **every** machine that writes the affected environments (rules are local, not inside archives).
Examples:

```json
"private_memory":  {"personal": ["*-repo-personal-*", "*-daytrade-*"], "enterprise": ["*-repo-clientx-*"]}
"blocked_origins": {"personal": ["enterprise"], "aggregated": ["clientx"]}
```

Then preview a merge and check the new `Skip` lines before you `--apply`.

## Not covered by the rules

- The single-slot `profile restore` (finding F-7). It restores everything in the archive, so use `env apply`.
- Memory already pushed in an archive. Changing the rules filters future writes; re-merge or re-export to rewrite an
  archive without the files.
- `snapshot diff` output: it prints contents of your own local files.

## Common mistakes

- **Assuming dotfiles are filtered.** Only memory is. Keep secrets out of files wsl-setup reads.
- **Changing `env.json` on one machine only.** Rules are local; the machine that writes an archive applies its own rules.
- **Restoring with `profile restore`** to move between environments. It has no boundaries (F-7).
- **Renaming a private project folder** so the pattern no longer matches. Check the `Skip` lines after any rename.
