# Appendix H. One plugin folder, two harnesses

<!-- version: 1.0.0 -->
[Index](../README.md) · used in steps 9.x, 10.8

## Definition

An **agent plugin** is a folder that an AI coding tool installs from a **marketplace** (a catalog file). This one carries a single **skill**: instructions the agent loads when the task is about GitHub access. The same folder serves Claude Code and Codex through one manifest each.

## Where it fits

File 9 installs it into isolated Claude Code and Codex configs; 10.8 installs it for real and tests the skill's behavior. The commands it tells agents to use are the ones tested in file 8.

## Layout

```text
GPTplugins/
├── .agents/plugins/marketplace.json          Codex catalog   ─┐ both list
├── .claude-plugin/marketplace.json           Claude catalog  ─┘ github-cli-token-switcher 2.1.1
└── plugins/github-cli-token-switcher/
    ├── plugin.json                           generic manifest
    ├── .codex-plugin/plugin.json             Codex manifest  (points at ./skills/)
    ├── .claude-plugin/plugin.json            Claude manifest (skills/ found automatically)
    ├── skills/github-cli-token-switcher/SKILL.md   ← the one skill both load
    ├── scripts/  docs/  tests/                     ← shared
```

Nothing is copied between the two: a change to `SKILL.md` or a script reaches both harnesses after a refresh.

## Install and refresh

| | Claude Code | Codex |
|---|---|---|
| register | `/plugin marketplace add ~/repo/tooling/GPTplugins` or `claude plugin marketplace add …` | `codex plugin marketplace add ~/repo/tooling/GPTplugins` |
| install | `/plugin install github-cli-token-switcher@gptplugins` | `codex plugin add github-cli-token-switcher@gptplugins` |
| refresh | `claude plugin marketplace update gptplugins` + `claude plugin update github-cli-token-switcher@gptplugins` | `codex plugin add …` again |
| then | restart the session | restart Codex |
| where it reads from | your checkout | a cached copy under `$CODEX_HOME/plugins/cache/` |

The plugin only teaches the agent; the shim must be installed separately (`gh-token-switcher.sh install`) for
plain `gh` to route.

## Release rule

Name and version must be identical in `plugin.json`, `.codex-plugin/plugin.json`, `.claude-plugin/plugin.json` and
the entry in `.claude-plugin/marketplace.json`. `tests/verify.sh` fails if they differ (9.5). Claude's validator
alone only warns, and at install time the plugin's own `plugin.json` wins.

## Cost and reach

`claude plugin details` (9.3): one skill, no hooks, no MCP server, about 36 tokens always on and about 600 when the
skill is used. With no hooks, the plugin can't run anything by itself.

## Common mistakes

- **A sandbox `CLAUDE_CONFIG_DIR` or `CODEX_HOME` left exported** after file 9: later commands then use the sandbox
  config. `unset` both.
- **Expecting the skill to log in.** Credential setup is always yours, in a terminal (`gh-token setup`).
- **Bumping one manifest.** Bump all four places together (release rule).
