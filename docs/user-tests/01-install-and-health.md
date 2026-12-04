# 1. Install and health

<!-- version: 1.0.0 -->
Covers the launcher, `setup`, `check` and the teardown preview on a fake machine. [Index](README.md) · previous:
[0. Setup](00-setup.md) · next: [2. Snapshots](02-snapshots.md)

## 1.1 The command list includes `env`

```bash
as_p --help
```

Example:

```text
Usage: wsl-setup <command> [options]

  install-cli    Add this command to ~/.local/bin
  uninstall-cli  Remove the command from ~/.local/bin
  setup          Install packages and configure this account
  check          Check packages, tools, and shell configuration
  snapshot       Save dated local copies of dotfiles and assistant settings
  profile        Export or restore an encrypted personal profile
  env            Keep named environments apart, compare, merge and port them
  sync           Preview or publish an environment snapshot
  teardown       Preview or roll back the setup

Run wsl-setup <command> --help for lifecycle options.
```

**Check:** the `env` line is there. `as_p env --help` lists `init, keygen, list, export, diff, merge, apply`.

## 1.2 Install the launcher

```bash
as_p install-cli
ls -l $p/.local/bin
```

Example:

```text
Installed ~/uat-wsl/personal/.local/bin/wsl-setup
Add this line to your shell startup file and open a new terminal:
export PATH="$HOME/.local/bin:$PATH"
lrwxrwxrwx 1 you you 45 Dec  3 11:32 wsl-setup -> /home/you/repo/tooling/wsl-setup/wsl-setup
```

**Check:** a symlink to the checkout, nothing copied. Running it again says `Already installed at …`.

## 1.3 Preview setup

```bash
as_p setup --dry-run
```

Example (end of the output):

```text
[dry-run] Configure ~/uat-wsl/personal/.bashrc and retain a backup if it exists
[dry-run] Configure ~/uat-wsl/personal/.zshrc and retain a backup if it exists
Preserved existing .gitconfig
[dry-run] Configure ~/uat-wsl/personal/.npmrc and retain a backup if it exists
Available: mmdc
Available: codex
Available: gemini
Available: bandit
Available: pip-audit
Available: safety
Run bash check.sh to inspect the result.
```

**Check:**
- nothing changed: `cat $p/.bashrc` still shows only the two lines from 0.2;
- `Available: gemini` appears. `gemini` is **not** in the public base lists; it comes from the personal overlay
  `~/uat-wsl/personal/.config/wsl-setup/inventory/npm-globals.txt` (Appendix E). On the enterprise machine
  (`as_e setup --dry-run`) you get `corp-cli` instead.

**If it differs:** `Available` lines depend on the tools installed on your real PATH; a missing tool shows as
`[dry-run] npm install …` instead, which is also fine.

## 1.4 Run setup on the fake machine

```bash
as_p setup
tail -3 $p/.bashrc
```

Example:

```text
Configured .bashrc
Configured .zshrc
Preserved existing .gitconfig
Configured .npmrc
…
# Paths for tools installed by WSL Setup
export PATH="$HOME/.local/bin:$HOME/.local/share/wsl-setup/tools/bin:$PATH"
```

**Check:** your two original `.bashrc` lines are still at the top; only the PATH block was added. `.gitconfig` was
preserved because it already existed. No `sudo` prompt (all system packages already present).

## 1.5 Health check

```bash
as_p check; echo "exit=$?"
```

Example (selected lines):

```text
[OK] gemini starts
[INFO] GitHub CLI authentication unavailable. Check gh auth status in your terminal.
[OK] .bashrc present
[OK] Git user.name configured
[INFO] Git user.email is unset
…
Required issues: 0
exit=0
```

**Check:** `Required issues: 0` and `[OK] gemini starts` (the overlay is also read by the health check). GitHub
authentication shows `[INFO]` because the fake HOME has no `gh` login: expected.

## 1.6 Teardown preview

```bash
as_p teardown --dry-run
```

Example:

```text
[dry-run] replace_file ~/uat-wsl/personal/.local/share/wsl-setup/files/.bashrc/original ~/uat-wsl/personal/.bashrc
[dry-run] Archive record and retain backup for .bashrc
[dry-run] rm -- ~/uat-wsl/personal/.zshrc
[dry-run] Archive record and retain backup for .zshrc
[dry-run] rm -- ~/uat-wsl/personal/.npmrc
[dry-run] Archive record and retain backup for .npmrc
System package removals planned: none. Use your package manager to review any manual removals.
```

**Check:** `.bashrc` would go back to the original two lines; `.zshrc` and `.npmrc` (which setup created) would be
removed; no system packages are removed. **Don't run the real teardown** here: later steps use these files. (After
file 6 changes `.bashrc`, the preview says `Preserved locally changed …/.bashrc` instead: teardown never overwrites
your later edits.)
