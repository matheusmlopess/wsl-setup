# 8. The GitHub CLI token switcher (sandbox, fake tokens)

<!-- version: 1.0.0 -->
Source: `~/repo/tooling/GPTplugins/plugins/github-cli-token-switcher` (v2.1.1). Concept:
[G. Token switcher](appendix/G-token-switcher.md).
[Index](README.md) · previous: [7. Package overlay and sync](07-package-overlay-and-sync.md) · next:
[9. Agent plugins](09-agent-plugins.md)

Everything here runs in an **isolated shell**: `HOME` is `~/uat-wsl/gh-home`, the environment is emptied with
`env -i` (so your real `GH_TOKEN` or `gh` login can't leak in), and the tokens are fake. GitHub answers
`401 Bad credentials`. That **is** the pass: it proves the request carried the fake token from the switcher's vault
and not your real login.

## 8.1 Open the isolated shell and install

The `gpg` wrapper supplies a fixed passphrase so GnuPG doesn't open a pinentry window. It exists only in this
sandbox; on your real machine GnuPG asks you (10.6).

```bash
S=~/uat-wsl; G=$S/gh-home; mkdir -p $G $S/ghbin && mkdir -p -m 700 $G/.gnupg
printf '#!/usr/bin/env bash\nexec /usr/bin/gpg --batch --pinentry-mode loopback --passphrase uat-only-passphrase "$@"\n' > $S/ghbin/gpg && chmod +x $S/ghbin/gpg
env -i HOME=$G GNUPGHOME=$G/.gnupg TERM=$TERM PATH=$G/.local/bin:$S/ghbin:/usr/bin:/bin bash --norc
```

You are now in the sandbox shell (prompt `bash-5.2$`). Every command until 8.14 runs **inside** it.

```bash
SW=/home/$(id -un)/repo/tooling/GPTplugins/plugins/github-cli-token-switcher/scripts/gh-token-switcher.sh
bash $SW install
ls -l ~/.local/bin; command -v gh
```

Example:

```text
Installed ~/uat-wsl/gh-home/.local/bin/gh, ~/uat-wsl/gh-home/.local/bin/gh-token and ~/uat-wsl/gh-home/.local/bin/gh-token-switcher.
In an already open shell, refresh cached commands: rehash (Zsh) or hash -r (Bash).
lrwxrwxrwx 1 you you     8 Dec  3 11:37 gh -> gh-token
-rwxr-xr-x 1 you you 23789 Dec  3 11:37 gh-token
lrwxrwxrwx 1 you you     8 Dec  3 11:37 gh-token-switcher -> gh-token
~/uat-wsl/gh-home/.local/bin/gh
```

**Check:** `gh` resolves to the shim, which is a link to `gh-token`. The real `/usr/bin/gh` is untouched.
`echo $GH_TOKEN` prints an empty line.

## 8.2 Nothing works before setup

```bash
gh-token status; echo "exit=$?"
```

Example:

```text
No active profile. Run: gh-token setup
exit=1
```

**Check:** without setup the shim has no profile and says so; it does not fall back to any other login.

## 8.3 Setup with fake tokens

```bash
gh-token setup
```

Type these at the prompts. Typed tokens are shown as `*`:

| Prompt | Type |
|---|---|
| `Personal fine-grained PAT for github.com:` | `fake-personal-pat` |
| `Enterprise hostname [github.com]:` | press Enter (`github.com`) |
| `Enterprise PAT for github.com:` | `fake-enterprise-pat` |

Example:

```text
Personal fine-grained PAT for github.com: *****************
Enterprise hostname [github.com]:
Enterprise PAT for github.com: *******************
Encrypted tokens saved. Active profile: personal.
```

**Check:** the tokens are never echoed. Piping them instead (`printf … | gh-token setup`) is refused with
`Run credential changes in your terminal.`, so a script or agent can't set credentials.

## 8.4 The vault

```bash
gh-token status
ls -l ~/.config/gh-token-switcher/ | cut -c1-10,40-
file ~/.config/gh-token-switcher/tokens.gpg | cut -d: -f2
grep -rl fake-personal-pat ~/.config || echo 'no plaintext token on disk'
```

Example:

```text
Active profile: personal
Host: github.com
Backend: legacy
-rw-------11:37 active
-rw-------11:37 enterprise.updated
-rw-------11:37 personal.updated
-rw-------11:37 repo-audit.py
-rw-------11:37 tokens.gpg
-rw-------11:37 windows-store.ps1
 PGP symmetric key encrypted data - AES with 256-bit key salted & iterated - SHA512 .
no plaintext token on disk
```

**Check:** every file is `600`, the only token store is the encrypted `tokens.gpg` ("legacy" = the GPG vault from
switcher v1, Appendix G), and the token text appears nowhere on disk.

## 8.5 Plain `gh` uses the saved default

```bash
gh api user --jq .login; echo "exit=$?"
```

Example:

```text
{
  "message": "Bad credentials",
  "documentation_url": "https://docs.github.com/rest",
  "status": "401"
}gh: Bad credentials (HTTP 401)
exit=1
```

**Check:** 401 = the fake personal token was sent. (In 10.6, with real tokens, this prints your login.)

## 8.6 Use the other profile for one command

```bash
GH_TOKEN_SWITCHER_PROFILE=enterprise gh api user --jq .login; gh-token status | head -1
```

Example:

```text
{ … the same 401 JSON as in 8.5 … }gh: Bad credentials (HTTP 401)
Active profile: personal
```

**Check:** the one-off override doesn't change the saved default (still `personal`). This is how an agent should
use the other account.

## 8.7 Switch the default

```bash
gh-token switch enterprise; gh-token status | head -1
gh-token switch personal;   gh-token status | head -1
```

Example:

```text
Active profile: enterprise
Active profile: enterprise
Active profile: personal
Active profile: personal
```

(Each `switch` prints the new profile itself, then `status` repeats it.)

**Check:** the saved default follows `switch` and ends back on `personal`; `cat ~/.config/gh-token-switcher/active`
prints `personal`.

## 8.8 The token can't be displayed

```bash
gh auth token; echo "exit=$?"
```

Example:

```text
Use /usr/bin/gh for native authentication management.
exit=2
```

**Check:** refused, nothing printed. Through the shim, no `gh` command reveals a managed token.

## 8.9 A profile can't be sent to another host

```bash
gh api --hostname elsewhere.example user; echo "exit=$?"
GH_TOKEN_SWITCHER_PROFILE=work gh api user; echo "exit=$?"
```

Example:

```text
Profile personal targets github.com. Select the right profile and explicitly target its host.
exit=2
Profile must be personal or enterprise.
exit=2
```

**Check:** the token for `github.com` is never sent to `elsewhere.example`; an unknown profile is refused, not
replaced by the default.

## 8.10 Fail closed: no silent fallback to another login

Plant a fake native `gh` login, then hide the vault:

```bash
mkdir -p ~/.config/gh && printf 'github.com:\n    oauth_token: native-fallback-token\n    user: someone\n' > ~/.config/gh/hosts.yml
mv ~/.config/gh-token-switcher/tokens.gpg ~/.config/gh-token-switcher/tokens.gpg.hidden
gh api user; echo "exit=$?"
mv ~/.config/gh-token-switcher/tokens.gpg.hidden ~/.config/gh-token-switcher/tokens.gpg
```

Example:

```text
Encrypted vault not found. Run: gh-token setup
Cannot access legacy for personal. Check the selected store in your terminal.
exit=1
```

**Check:** the request **stops**. It doesn't fall back to the `hosts.yml` login, which would mean running under the
wrong account. No `401` line appears, because nothing was sent.

## 8.11 Change a backend, and a failed change keeps the old one

```bash
gh-token backend set enterprise gpg; gh-token status
gh-token backend set personal linux-keyring; echo "exit=$?"; gh-token status
```

Example:

```text
enterprise backend: gpg. Saved selection unchanged.
Active profile: personal
Host: github.com
Backend: legacy
timeout: failed to run command 'secret-tool': No such file or directory
Write failed for linux-keyring. Previous backend retained.
exit=1
Active profile: personal
Host: github.com
Backend: legacy
```

**Check:** the move to `gpg` succeeds. `status` shows the **active** profile's backend, so it still says `legacy`
for personal. The Linux keyring fails here (no `secret-tool`) and personal keeps its old store. Backends:
`windows`, `linux-keyring`, `gpg`, `native` (personal only) (Appendix G).

## 8.12 Roll back

```bash
gh-token backend rollback enterprise; echo "exit=$?"
```

Example:

```text
Restored enterprise backend: legacy. Saved selection unchanged.
exit=0
```

**Check:** enterprise is back on the vault it used before 8.11, and the active profile is still `personal`.

## 8.13 Rotate a token

```bash
gh-token update enterprise          # type: fake-rotated-pat
GH_TOKEN_SWITCHER_PROFILE=enterprise gh api user >/dev/null 2>&1; echo "exit=$? (401 expected)"
ls ~/.config/gh-token-switcher/*.updated
gh-token reminders; echo "exit=$?"
```

Example:

```text
Replacement enterprise PAT: ****************
Updated encrypted enterprise token. Active selection preserved.
exit=1 (401 expected)
~/uat-wsl/gh-home/.config/gh-token-switcher/enterprise.updated
~/uat-wsl/gh-home/.config/gh-token-switcher/personal.updated
exit=0
```

**Check:** the default profile is still `personal`. `*.updated` record the rotation dates; `reminders` prints
nothing while no token is close to its estimated expiry.

## 8.14 Audit a folder of repositories

```bash
gh-token-switcher --all /home/$(id -un)/uat-wsl
exit
```

Example:

```text
Scanning ~/uat-wsl

GitHub repositories
  (none)

Local repositories
  Checkout path  Checkouts  Remote
  ━━━━━━━━━━━━━  ━━━━━━━━━  ━━━━━━━━━━
  legacy-repo    1          Local only
  ─────────────  ─────────  ──────────
  profile-repo   1          Local only

2 checkouts and 0 standalone Git directories across 2 local repositories. 0 distinct GitHub remotes checked.
```

**Check:** both sandbox repos are listed as local only. (If `~/uat-wsl/gptcopy` from 9.5 exists, it appears as a
GitHub repository with `Auth failed`: the fake personal token can't see your private repo. That's expected.) `exit` leaves the sandbox shell. On your real `~/repo`
(10.6), GitHub remotes are checked with one profile per remote, and the result shows visibility.

## 8.15 The offline test suite

Back in your normal terminal:

```bash
T=~/repo/tooling/GPTplugins/plugins/github-cli-token-switcher/tests/verify.sh
bash $T
WSL_SETUP_CHECK=~/repo/tooling/wsl-setup/check.sh bash $T | tail -2
```

Example:

```text
PASS: Codex and Claude Code manifests agree on github-cli-token-switcher@2.1.1.
PASS: installed shim, all backends, one-command routing, rollback, fail-closed access, and credential hygiene.
PASS: WSL Setup health check uses masked gh auth status through the shim.
PASS: installed shim, all backends, one-command routing, rollback, fail-closed access, and credential hygiene.
```

**Check:** all PASS. The suite uses a mock `gh` and never contacts GitHub. The second run also proves that
`wsl-setup check` works through the shim.
