# Appendix A. Environments, machines and keys

<!-- version: 1.0.0 -->
[Index](../README.md) · used in steps 4.x, 6.6, 10.x

## Where it fits

Every `env` command names environments and needs their keys. File 4 creates them, file 6 moves them between the two fake machines, and file 10 does the same with your real enterprise key. The other appendices assume these words: B is what an environment *contains*, C how two are combined, D what may cross between them.

## Definitions

| Term | Means | Lives in |
|---|---|---|
| **Machine** | one Linux/WSL account: its dotfiles, Claude/Codex settings and memory | your `HOME` |
| **Environment** | a named, encrypted copy of a machine's configuration, possibly combined from several | `wsl-setup-profile/envs/<name>/profile.tar.gpg` |
| **This machine's environment** | the name a machine exports itself as | `~/.config/wsl-setup/env.json` → `"this"` |
| **Key** | a random passphrase that encrypts and decrypts **one** environment | `~/.local/state/wsl-setup/keys/<name>.key` (mode 600) |
| **Profile repository** | a private git repo holding the encrypted archives; it never holds keys | e.g. `~/repo/tooling/wsl-setup-profile` |

A machine and an environment are different things. Your personal laptop *is* the `personal` machine and *exports*
the `personal` environment; it can also *read* `enterprise` and *build* `aggregated` if it holds those keys.

## The picture

```text
            ENTERPRISE MACHINE                          PERSONAL MACHINE
            this = enterprise                           this = personal
            keys: enterprise                            keys: personal, enterprise, aggregated
                  aggregated (optional)
                 │                                             │
   env export enterprise                          env export personal
                 │                                             │
                 ▼                                             ▼
   ┌──────────────────────────── wsl-setup-profile (private git) ───────────────────────────┐
   │  envs/enterprise/profile.tar.gpg   envs/personal/profile.tar.gpg   envs/aggregated/... │
   │  (profile.tar.gpg at the root = legacy enterprise, until it is moved)                  │
   └────────────────────────────────────────────────────────────────────────────────────────┘
                 ▲                                             │
                 │                      env merge enterprise personal --into aggregated
   env apply aggregated                                         │
                 └──────────────────────── aggregated ◄─────────┘
```

## Why one key per environment

- **Separation by cryptography, not by convention.** The enterprise machine can hold the whole profile repository
  and still not read `personal`, because it doesn't have that key (step 4.6).
- **Different trust.** Your work laptop may be managed by your employer. Give it `enterprise` and maybe
  `aggregated`, never `personal`.
- **Different lifetimes.** Rotating one key (new key, re-export) doesn't touch the others.

## Who needs which key

| Operation | Keys needed on the machine running it |
|---|---|
| `env export NAME` | NAME (and NAME must be this machine) |
| `env diff A B` | A and B (`@local` needs none) |
| `env merge S1 S2 --into T` | S1, S2 (unless `@local`) and T |
| `env apply NAME` | NAME |
| `env list` | none (shows `key present` / `no key here`) |

## Worked example (from file 4)

```text
personal machine:   keys/personal.key  keys/aggregated.key  keys/enterprise.key (copied in 4.6)
enterprise machine: keys/enterprise.key  keys/aggregated.key (copied in 6.6)

as_e env list  →  personal … no key here      ← the enterprise machine can't read your personal environment
```

## Scenarios

| You want to… | Do |
|---|---|
| Set up a new personal laptop like the old one | copy `personal.key`, clone the profile repo, `env init personal`, `env apply personal --mode replace --apply`, `setup` |
| Give a new work laptop the enterprise lab | copy `enterprise.key` only; `env init enterprise`, `env apply enterprise --mode replace --apply` |
| Try the combined lab somewhere disposable | copy `aggregated.key`; `env init lab-test`; `env apply aggregated --apply` |
| Stop a machine from reading an environment | you can't take a copied key back. Make a new key, re-export or re-merge with it, push, and delete the old key everywhere |

## Common mistakes

- **Exporting under another name.** `env export enterprise` on the personal machine would replace the enterprise lab
  with personal settings. It is refused (4.5). To *add* to another environment, use `env merge @local --into NAME`.
- **`env keygen` for an environment that already has an archive.** A new key can't open the old archive. Copy the
  existing key instead (4.9).
- **Keys in git or chat.** The profile repo's `.gitignore` only allows `README.md`, `.gitignore` and
  `profile.tar.gpg` files, so a key file in the checkout is ignored. Still, keep keys out of the checkout entirely.
- **Losing the only copy of a key.** Everything encrypted with it is gone. Keep a backup (a password manager is fine).
- **The legacy `profile.key`.** On the enterprise machine the single-slot key is still accepted as the enterprise
  key, for **reading** only. It is never used to write, because on another machine `profile.key` may belong to a
  different environment (finding F-1).
