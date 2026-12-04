# Appendix G. The GitHub CLI token switcher

<!-- version: 1.0.0 -->
[Index](../README.md) · used in steps 8.x, 10.7

## Definition

The **token switcher** is a stand-in `gh` command that runs the real GitHub CLI with the token of one of two profiles (`personal`, `enterprise`), loaded from a store you choose, and refuses anything that would reveal a token or send it to the wrong host.

## Where it fits

File 8 tests it in a sandbox with fake tokens; 10.7 installs it for real; the plugin from Appendix H teaches agents to use it. `wsl-setup check` reports GitHub login through it (8.15).

## What it is

A **shim**: `~/.local/bin/gh` is a link to `gh-token`, which comes before `/usr/bin/gh` on your PATH. Every plain
`gh` call goes through it. It picks a profile, loads that profile's token from the chosen store, and runs the real
`gh` with the token in its environment only.

```text
you / agent ── gh repo view … ──► ~/.local/bin/gh (shim)
                                     │ 1. profile = $GH_TOKEN_SWITCHER_PROFILE or the saved default
                                     │ 2. check the target host matches the profile's host
                                     │ 3. refuse token-revealing commands (gh auth token, …)
                                     │ 4. read the token from the profile's backend ── fail? STOP
                                     ▼
                       GH_TOKEN=… /usr/bin/gh repo view …   (token only in this process)
```

## Profiles

Exactly two: `personal` (always `github.com`) and `enterprise` (any host, chosen at setup; `github.com` if your
company uses github.com with a separate account).

| Selecting | Effect |
|---|---|
| `gh-token switch PROFILE` | changes the **saved default** for every later `gh` call |
| `GH_TOKEN_SWITCHER_PROFILE=PROFILE gh …` | one command only; the default is unchanged (8.6) |
| `gh-token run PROFILE -- …` | same as the line above, older syntax |

Agents are told to use the one-command form and never change your default unless you ask.

## Backends (where tokens are stored)

| Backend | Store | Notes |
|---|---|---|
| `legacy` | GPG vault `~/.config/gh-token-switcher/tokens.gpg` (both tokens) | what `gh-token setup` creates; asks for a passphrase when the GPG agent cache expires |
| `gpg` | per-profile GPG slot | same protection, one profile at a time |
| `windows` | Windows Credential Manager via PowerShell interop | recommended on WSL with a signed-in Windows user |
| `linux-keyring` | Secret Service (`secret-tool`) | needs an unlocked keyring in the D-Bus session; fails cleanly otherwise (8.11) |
| `native` | the real `gh`'s own login | personal only. `gh` may store it in plain text (`hosts.yml`) when no keyring exists |

`backend set` validates the new store before switching and keeps the old credential, so `backend rollback` can
return to it (8.12).

## Safety properties tested in file 8

| Property | Step |
|---|---|
| tokens typed only in a terminal, masked | 8.3 |
| no plaintext token on disk (vault mode) | 8.4 |
| one-command override doesn't change the default | 8.6 |
| `gh auth token` and other display options refused | 8.8 |
| a profile's token never goes to another host | 8.9 |
| unknown profile refused, not defaulted | 8.9 |
| missing or locked store → stop, **no fallback** to another login | 8.10 |
| failed backend change keeps the old one | 8.11 |

What it doesn't protect against (from its security report): another process of your user reading the running `gh`
process's environment, a compromised account, or `gh` extensions you didn't vet.

## Git is separate

The shim manages `gh` commands. Git over HTTPS asks its credential helper. If your `~/.gitconfig` says
`helper = !/usr/bin/gh auth git-credential`, Git uses the real `gh`'s native login and ignores the switcher, and it
breaks once you log the native `gh` out (finding F-11). `helper = !gh auth git-credential` doesn't help: the shim
refuses `gh auth git-credential` like any other `gh auth` command except `status`, because a credential helper's job
is to hand the token over. Give Git its own store, such as Windows Git Credential Manager (step 10.7).

## Common mistakes

- **`command -v gh` still shows `/usr/bin/gh`** in an open shell: run `rehash` (zsh) or `hash -r` (bash), or put
  `~/.local/bin` first on PATH.
- **A `GH_TOKEN` exported in your shell profile.** The shim clears it for its own calls, but other tools still see
  it. Remove it.
- **Logging out native `gh` before the switcher works.** You lose GitHub access until you log in again.
