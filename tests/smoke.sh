#!/usr/bin/env bash
set -euo pipefail
project=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

case "${1:-}" in
  container)
    [[ -e /.dockerenv ]] || { printf 'Run the container smoke test through tests/container-smoke.sh.\n' >&2; exit 1; }
    if (( EUID == 0 )); then
      source /etc/os-release
      case "$ID" in
        ubuntu)
          apt-get update
          DEBIAN_FRONTEND=noninteractive apt-get install -y sudo ca-certificates ;;
        fedora)
          dnf install -y sudo shadow-utils ca-certificates ;;
        arch)
          pacman-key --init
          pacman-key --populate archlinux
          pacman -Syu --needed --noconfirm sudo ca-certificates ;;
        opensuse-tumbleweed)
          zypper --non-interactive install sudo shadow ca-certificates ;;
        *) printf 'Unsupported smoke image: %s\n' "$ID" >&2; exit 1 ;;
      esac
      useradd -m -s /bin/bash smoke
      printf 'smoke ALL=(ALL) NOPASSWD: ALL\n' > /etc/sudoers.d/smoke
      chmod 440 /etc/sudoers.d/smoke
      exec sudo -Hu smoke bash "$0" container
    fi

    printf '# original Bash fixture\n' > "$HOME/.bashrc"
    printf '# original Zsh fixture\n' > "$HOME/.zshrc"
    work=$(mktemp -d)
    trap 'rm -rf -- "$work"' EXIT
    cp "$HOME/.bashrc" "$HOME/.zshrc" "$work"
    sha256sum "$HOME/.bashrc" "$HOME/.zshrc" > "$work/original"
    bash "$project/setup.sh" --dry-run
    sha256sum --check "$work/original"
    [[ ! -e $HOME/.local/share/wsl-setup ]]
    # Mermaid's browser download is outside the CLI startup smoke test.
    export PUPPETEER_SKIP_DOWNLOAD=true
    bash "$project/setup.sh"
    sha256sum "$HOME/.bashrc" "$HOME/.zshrc" > "$work/installed"
    bash "$project/setup.sh"
    sha256sum --check "$work/installed"
    bash "$project/check.sh" --shell-smoke
    mkdir "$work/bin"
    printf '#!/bin/sh\nexit 42\n' > "$work/bin/jq"
    chmod +x "$work/bin/jq"
    PATH="$work/bin:$PATH" bash "$project/check.sh" --dry-run > "$work/inventory"
    grep -Fx '[FOUND] jq on PATH' "$work/inventory"
    if PATH="$work/bin:$PATH" bash "$project/check.sh" > "$work/health"; then
      printf 'Expected a required command failure\n' >&2
      exit 1
    fi
    grep -Fx '[REQUIRED] jq found but failed to start (exit 42)' "$work/health"
    bash "$project/teardown.sh" --dry-run
    sha256sum --check "$work/installed"
    bash "$project/teardown.sh"
    for shell in bash zsh; do
      cmp "$work/.${shell}rc" "$HOME/.${shell}rc"
      backups=("$HOME/.local/share/wsl-setup/backups/.${shell}rc."*/record/original)
      (( ${#backups[@]} == 1 ))
      cmp "$work/.${shell}rc" "${backups[0]}"
    done
    [[ ! -e $HOME/.local/share/wsl-setup/tools/bin/codex ]]
    printf 'Container setup, rerun, fresh shells and rollback passed.\n'
    ;;
  wsl)
    [[ $(uname -r) == *[Mm]icrosoft* ]] || { printf 'Run the WSL smoke test on a WSL kernel.\n' >&2; exit 1; }
    fixture=$(mktemp -d)
    trap 'rm -rf -- "$fixture"' EXIT
    prefix="$fixture/.local/share/wsl-setup/tools/bin"
    mkdir -p "$prefix"
    printf '#!/bin/sh\n[ "$1" = --version ]\n' > "$prefix/codex"
    chmod +x "$prefix/codex"
    for shell in bash zsh; do
      printf '%s\n' 'export PATH="$HOME/.local/share/wsl-setup/tools/bin:$PATH"' > "$fixture/.${shell}rc"
    done
    env HOME="$fixture" bash "$project/check.sh" --shell-smoke | tee "$fixture/check.out"
    [[ $(grep -cFx '[OK] codex starts' "$fixture/check.out") == 3 ]]
    printf 'WSL2 fresh Bash and Zsh PATH smoke passed with a disposable home and CLI fixture.\n'
    ;;
  *) printf 'Usage: bash tests/smoke.sh {container|wsl}\n' >&2; exit 2 ;;
esac
