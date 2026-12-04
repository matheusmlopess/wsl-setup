# WSL Setup agent instructions

These instructions apply to the tool checkout. Starter templates have their own instructions.

## Run tasks through the CLI

Use `wsl-setup` from any directory when installed. Otherwise invoke `bash /absolute/path/to/wsl_setup/wsl-setup` with the same arguments. Run the command when the user asks you to perform the corresponding action. Report the exit status, a brief result, and any step that requires their interaction.

| User intent | Command |
| --- | --- |
| Check the environment | `wsl-setup check` |
| Preview installation | `wsl-setup setup --dry-run` |
| Install or repair | Preview, then run `wsl-setup setup` when requested |
| Check startup PATH | `wsl-setup check --shell-smoke` |
| Save a local configuration version | `wsl-setup snapshot save` |
| List, verify, or compare versions | `wsl-setup snapshot list`, `verify`, or `diff` |
| Prepare an encrypted backup | Save a new snapshot, then `wsl-setup profile export <private-checkout>/profile.tar.gpg` |
| Reuse a private profile | `wsl-setup profile restore --repo <private-repo-url> --key <key-path>`; add `--apply` when asked to restore |
| Name this machine's environment | `wsl-setup env init NAME --repo-dir <private-checkout>` |
| Compare environments | `wsl-setup env diff A B` (`@local` = this machine) |
| Save this machine as an environment | `wsl-setup env export NAME`, then `--apply` when asked |
| Build or refresh a combined lab | `wsl-setup env merge enterprise personal --into aggregated`, then `--apply` when asked |
| Bring another environment here | `wsl-setup env apply NAME` (append preview), then `--apply` when asked |
| Preview or apply rollback | `wsl-setup teardown --dry-run`; run `wsl-setup teardown` when requested |

Use the user's account. Git authentication, sudo passwords, and key transfer are interactive when needed. Keep keys, authentication files, plaintext snapshots, and personal configuration out of Git. Publish only an encrypted archive to the verified private profile repository when asked. Summarize snapshot diffs by path or count by default. Run every `env` command as a preview first and report its Create, Append, Conflict and Skip lines. Never edit `env.json` boundary rules, move keys between machines, or commit and push the profile repository unless the user asks. Raw diffs can contain credentials and private memory.

Follow the public source and private profile workflow in [README.md](README.md). Use the existing package manifests and test fixtures for code changes.

If the GitHub CLI token switcher is installed, use plain `gh` for GitHub actions. Use `GH_TOKEN_SWITCHER_PROFILE=personal gh …` or the enterprise equivalent only when the task calls for that profile. Preserve the saved default and check access with masked `gh auth status`. If the user asks to check a directory of repositories, use `gh-token-switcher --all PATH` when available.
