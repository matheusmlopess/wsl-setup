# 9. The plugin in Claude Code and Codex

<!-- version: 1.0.0 -->
One plugin folder, two harnesses. Concept: [H. Agent plugins](appendix/H-agent-plugins.md).
[Index](README.md) · previous: [8. Token switcher](08-token-switcher.md) · next: [10. Real machine](10-real-machine.md)

Steps 9.2 and 9.4 use **isolated config folders** (`CLAUDE_CONFIG_DIR`, `CODEX_HOME`) inside the sandbox, so your
real Claude Code and Codex settings don't change. 10.8 installs it for real.

## 9.1 Validate the manifests

```bash
cd ~/repo/tooling/GPTplugins
claude plugin validate . | tail -1
claude plugin validate plugins/github-cli-token-switcher | tail -1
git diff --quiet -- plugins/github-cli-token-switcher/.codex-plugin plugins/github-cli-token-switcher/plugin.json && echo "codex manifest unchanged"
```

Example:

```text
✔ Validation passed
✔ Validation passed
codex manifest unchanged
```

**Check:** both pass, and the plugin's Codex manifest is untouched by the port. The plugin check also prints one
warning, `No icon (ICON_MISSING)`. That only matters for a public directory listing. If the marketplaces list more
plugins than this one, that's fine: these tests only look at `github-cli-token-switcher`.

## 9.2 Install in Claude Code (isolated)

```bash
export CLAUDE_CONFIG_DIR=~/uat-wsl/claude-cfg; mkdir -p $CLAUDE_CONFIG_DIR
claude plugin marketplace add ~/repo/tooling/GPTplugins
claude plugin install github-cli-token-switcher@gptplugins
claude plugin list | sed -n '1,7p'
```

Example:

```text
Adding marketplace…✔ Successfully added marketplace: gptplugins (declared in user settings)
Installing plugin "github-cli-token-switcher@gptplugins"...✔ Successfully installed plugin: github-cli-token-switcher@gptplugins (scope: user)
Installed plugins:

  ❯ github-cli-token-switcher@gptplugins
    Version: 2.1.1
    Read from: /home/you/repo/tooling/GPTplugins/plugins/github-cli-token-switcher
    Scope: user
    Status: ✔ enabled
```

**Check:** version 2.1.1, enabled, read straight from your checkout (so edits show up after
`claude plugin marketplace update gptplugins`).

## 9.3 What it adds to a session

```bash
claude plugin details github-cli-token-switcher@gptplugins | sed -n '1,10p;12,13p'
unset CLAUDE_CONFIG_DIR
```

Example:

```text
github-cli-token-switcher 2.1.1
  Description: Use plain gh with personal or enterprise profiles and OS credential storage.
  Source: github-cli-token-switcher@gptplugins

Component inventory
  Skills (1)  github-cli-token-switcher
  Agents (0)
  Hooks (0)
  MCP servers (0)
  LSP servers (0)
Projected token cost
  Always-on:   ~36 tok   added to every session
```

**Check:** one skill and nothing else: no hooks, no MCP server. The plugin can't run anything by itself; it only
tells the agent how to use `gh` safely. About 36 tokens per session; the full skill (~600 tokens) loads only when used.
**Don't forget** `unset CLAUDE_CONFIG_DIR`, or later `claude` commands in this terminal keep using the sandbox config.

## 9.4 Install in Codex (isolated)

```bash
export CODEX_HOME=~/uat-wsl/codex-home; mkdir -p $CODEX_HOME
codex plugin marketplace add ~/repo/tooling/GPTplugins
codex plugin add github-cli-token-switcher@gptplugins
codex plugin list | grep -E '^PLUGIN|^github-cli-token-switcher'
unset CODEX_HOME
```

Example:

```text
Added marketplace `gptplugins` from /home/you/repo/tooling/GPTplugins.
Installed marketplace root: /home/you/repo/tooling/GPTplugins
Added plugin `github-cli-token-switcher` from marketplace `gptplugins`.
Installed plugin root: ~/uat-wsl/codex-home/plugins/cache/gptplugins/github-cli-token-switcher/2.1.1
PLUGIN                                STATUS              VERSION  SOURCE
github-cli-token-switcher@gptplugins  installed, enabled  2.1.1    /home/you/repo/tooling/GPTplugins/plugins/github-cli-token-switcher
```

**Check:** same id and version as Claude Code. Codex reads `.agents/plugins/marketplace.json`; Claude Code reads
`.claude-plugin/marketplace.json`. Both point at the same folder.
**If you see** `WARNING: … could not create PATH aliases … under temporary dir "/tmp"`: that only happens when
`CODEX_HOME` is under `/tmp`. It is harmless.

## 9.5 *(optional)* A version mismatch is caught

Work on a copy, never on the checkout:

```bash
rm -rf ~/uat-wsl/gptcopy && cp -r ~/repo/tooling/GPTplugins ~/uat-wsl/gptcopy && cd ~/uat-wsl/gptcopy
sed -i 's/"version": "2.1.1"/"version": "2.1.2"/' plugins/github-cli-token-switcher/.claude-plugin/plugin.json
bash plugins/github-cli-token-switcher/tests/verify.sh; echo "exit=$?"
claude plugin validate . | tail -3
cd - >/dev/null
```

Example:

```text
Manifest name/version mismatch:
github-cli-token-switcher@2.1.1
github-cli-token-switcher@2.1.2
exit=1
  ❯ plugins[0].version: Entry declares version "2.1.1" but plugins/github-cli-token-switcher/.claude-plugin/plugin.json says "2.1.2". At install time, plugin.json wins (calculatePluginVersion precedence) — the entry version is silently ignored. Update this entry to "2.1.2" to match.

✔ Validation passed with warnings
```

**Check:** the repo's own test **fails** (exit 1), while Claude's validator only warns. That's why the release rule
in `AGENTS.md` and `docs/INTEGRATION.md` is "bump all three manifests and the Claude marketplace entry together",
enforced by `verify.sh`.

## The skill in a real session

The skill's behavior (which `gh` commands an agent runs and what it refuses) is tested in 10.8, on your real machine
with real tokens, because it needs the shim and a working login.
