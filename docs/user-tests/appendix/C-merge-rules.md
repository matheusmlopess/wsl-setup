# Appendix C. Append-only merges

<!-- version: 1.0.0 -->
[Index](../README.md) · used in steps 5.x, 6.x, 10.5

## Definition

An **append-only merge** combines a target (an archive or this machine) with one or more sources so that the target loses nothing, the source's additions are kept together in a labelled block, and running it again is a no-op. A **conflict** is one setting with two different values.

## Where it fits

`env merge` (file 5) uses it to build or update an archive; `env apply` in append mode (file 6) uses it to update the live machine. `env apply --mode replace` and the old `profile restore` don't merge at all: they overwrite whole files.

`env merge` and `env apply` (append mode) share one engine, `lib/merge.py`. It has three promises:

1. **Nothing is deleted.** The target keeps every line, key and file it had.
2. **What is added is labelled.** Each source's additions sit in one block named after it.
3. **Running again is a no-op.** The same merge gives byte-identical output (steps 5.3, 6.4).

## Per file type

| Type | Files | Rule |
|---|---|---|
| Lines | `.bashrc .zshrc .profile …`, `.npmrc`, `.codex/rules/*.rules` | missing hunks go into a `# >>> wsl-setup merge: from NAME >>>` block |
| INI | `.gitconfig` | same, and every appended key carries its `[section]` header |
| JSON | `.claude/settings*.json` | key-by-key union; lists unioned; a different scalar value is a conflict |
| Markdown | memory and `CLAUDE.md`/`AGENTS.md` | missing file: copied. Different text at the same path: appended under `## From NAME` |
| Package lists | `inventory/*.txt` | entries the target lacks (by package/feature name) go into a block |
| Other | `.codex/config.toml` | kept as is in the target; reported as a conflict; `--prefer` takes the source's whole file |

Files that exist only in the source are copied as they are (`Create`).

## Lines: how a hunk is chosen

```text
target .bashrc                         source .bashrc (enterprise)
───────────────                        ──────────────────────────
export EDITOR=vim          ◄── same setting, different value → CONFLICT, line not copied
alias ll="ls -l"           ◄── identical → nothing to do
                                       export HTTPS_PROXY=…        ┐
                                       corp_login() {              │ only in source → one hunk,
                                         echo "corp login"         │ copied whole, in order
                                       }                           ┘

result:
export EDITOR=vim
alias ll="ls -l"

# >>> wsl-setup merge: from enterprise >>>
export HTTPS_PROXY=…
corp_login() {
  echo "corp login"
}
# <<< wsl-setup merge: from enterprise <<<
```

Hunks are copied whole, so a function body, an `if … fi` or a heredoc never gets split. A hunk whose lines all
exist somewhere in the target already (a lone `}` or `fi`) is skipped.

## What counts as a conflict

A conflict is **the same setting with a different value**:

| File | Setting key | Conflict example | Not a conflict |
|---|---|---|---|
| shell | `NAME=` / `export NAME=` / `declare NAME=` | `EDITOR=vim` vs `EDITOR=nano` | `export PATH="$HOME/bin:$PATH"` (extends itself: additive) |
| shell | `alias NAME=` | `alias ll='ls -l'` vs `alias ll='ls -la'` | a new alias |
| `.gitconfig` | `[section]` + key | `[user] email = a` vs `email = b` | a key the target's section lacks |
| JSON | the key path | `.theme`: `"dark"` vs `"light"` | a new key, or new list items |

Shell and Git conflicts name the setting but **never print a value** (values can be tokens). JSON conflicts show
up to 40 characters of each value, because they are settings, not secrets. Put secrets in env files, never in
`settings.json`.

## Who wins

| Situation | Winner |
|---|---|
| default | the **target** (for `apply`: this machine; for `merge`: the existing archive, or the first source when the target is new) |
| `--prefer NAME` | that source. JSON: its value replaces the target's. Shell/Git: its line is appended in its block and wins because the file is read top to bottom; the old line stays above, and the conflict keeps being reported |
| several sources | applied left to right; each later source only adds what is still missing |

Example from 5.4: after `--prefer personal`, `theme` is resolved, but `EDITOR` is still reported, because
`EDITOR=nano` is still in the file above the personal block. Delete it by hand if you want the report to go away.

## Reruns and updates

On a rerun, the engine first removes the old `from NAME` block, recomputes what NAME adds, and puts the new block
**where the old one was**. So:

- unchanged source → identical file (5.3, 6.4);
- the source gained a line → the block grows in place;
- the source dropped a line → the block shrinks (the only time anything disappears, and only inside the block that
  source owns);
- your own edits outside the blocks are never touched. If you edit **inside** a block, the next merge from that
  source replaces your edit. Move a line out of the block to keep it.

## Common mistakes

- **Expecting `apply` to switch values.** Append keeps this machine's values. Use `--prefer NAME` (or
  `--mode replace` for whole files) to let the other side win.
- **Merging in the wrong order.** For a new aggregated lab the first source is the base and wins conflicts.
- **Editing inside a block** (see above).
- **Treating `Skip` as an error.** Skipped files were held back on purpose by the boundary rules (Appendix D).
