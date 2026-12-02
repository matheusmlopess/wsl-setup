"""Save private versions of workstation settings and assistant memory."""

import argparse
import difflib
import hashlib
import io
import json
import os
from pathlib import Path
import re
import shutil
import stat
import sys
import tempfile
from datetime import datetime, timezone


DOTFILES = (
    ".bashrc", ".bash_aliases", ".bash_profile", ".bash_login", ".profile",
    ".zshrc", ".zshenv", ".zprofile", ".zlogin", ".gitconfig", ".npmrc",
)
CLAUDE_FILES = (".claude/CLAUDE.md", ".claude/settings.json", ".claude/settings.local.json")
CODEX_FILES = (".codex/config.toml", ".codex/AGENTS.md", ".codex/AGENTS.override.md")
VERSION = re.compile(r"[0-9]{8}T[0-9]{6}\.[0-9]{6}Z")


def find_path(root, relative, *, directory=False):
    """Look up an allowlisted path without following links or special files."""
    path = Path(relative)
    parts = path.parts
    if path.is_absolute() or not parts or ".." in parts:
        raise ValueError("Invalid relative snapshot path.")
    for index, part in enumerate(parts):
        root = root / part
        try:
            mode = root.lstat().st_mode
        except FileNotFoundError:
            return None
        is_leaf = index == len(parts) - 1
        check = stat.S_ISREG if is_leaf and not directory else stat.S_ISDIR
        if not check(mode):
            return None
    return root


def files_in(root, suffix):
    def fail(error):
        raise error

    for directory, subdirs, files in os.walk(root, onerror=fail, followlinks=False):
        current = Path(directory)
        subdirs[:] = [name for name in subdirs
                      if not name.startswith(".") and not (current / name).is_symlink()]
        for name in files:
            if not name.startswith(".") and name.endswith(suffix):
                path = find_path(current, name)
                if path is not None:
                    yield path


def selections(home):
    groups = {
        label: [path for relative in paths if (path := find_path(home, relative)) is not None]
        for label, paths in (
            ("Dotfiles", DOTFILES), ("Claude", CLAUDE_FILES), ("Codex", CODEX_FILES)
        )
    }

    for group, relative, suffix in (
        ("Claude", ".claude/rules", ".md"),
        ("Codex", ".codex/rules", ".rules"),
        ("Codex", ".codex/memories", ".md"),
    ):
        if (path := find_path(home, relative, directory=True)) is not None:
            groups[group].extend(files_in(path, suffix))

    projects = find_path(home, ".claude/projects", directory=True)
    if projects is not None:
        for project in projects.iterdir():
            if project.name.startswith("."):
                continue
            memory = find_path(projects, f"{project.name}/memory", directory=True)
            if memory is not None:
                groups["Claude"].extend(files_in(memory, ".md"))
    return groups


def storage(home, create=False):
    path = home
    for part in (".local", "state", "wsl-setup", "snapshots"):
        path = path / part
        if create:
            path.mkdir(mode=0o700, exist_ok=True)
        try:
            info = path.lstat()
        except FileNotFoundError:
            return None
        if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid():
            raise ValueError(f"Snapshot directory must be owned by this user and cannot be a symlink: {path}")
        if info.st_mode & 0o022:
            raise ValueError(f"Snapshot directory cannot be writable by other users: {path}")
    if info.st_mode & 0o077:
        raise ValueError(f"Run chmod 700 on the snapshot directory: {path}")
    return path


def copy_digest(source, destination=None):
    fd = os.open(source, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    digest = hashlib.sha256()
    with os.fdopen(fd, "rb") as stream:
        before = os.fstat(stream.fileno())
        if not stat.S_ISREG(before.st_mode):
            raise ValueError(f"Not a regular file: {source}")
        while chunk := stream.read(1024 * 1024):
            digest.update(chunk)
            if destination is not None:
                destination.write(chunk)
        after = os.fstat(stream.fileno())
    if (before.st_size, before.st_mtime_ns, before.st_ctime_ns) != (
        after.st_size, after.st_mtime_ns, after.st_ctime_ns
    ):
        raise ValueError(f"File changed during the snapshot. Retry when it is idle: {source}")
    return digest.hexdigest(), before


def save(home, dry_run):
    groups = selections(home)
    for group, paths in groups.items():
        print(f"{group}: {len(paths)} file(s)")
    if dry_run:
        print(f"Destination: {home / '.local/state/wsl-setup/snapshots'}")
        return 0
    if not any(groups.values()):
        raise ValueError("No configuration or memory files found.")

    root = storage(home, create=True)
    version = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S.%fZ")
    staging = Path(tempfile.mkdtemp(prefix=".pending-", dir=root))
    entries = []
    try:
        for group, paths in groups.items():
            for path in sorted(paths):
                relative = path.relative_to(home)
                if find_path(home, relative) is None:
                    raise ValueError(f"Source path changed during snapshot: {path}")
                target = staging / "home" / relative
                target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
                with target.open("xb") as file:
                    digest, info = copy_digest(path, file)
                entries.append({
                    "group": group, "path": relative.as_posix(), "sha256": digest,
                    "bytes": info.st_size, "original_mode": oct(stat.S_IMODE(info.st_mode)),
                })
        with (staging / "manifest.json").open("x", encoding="utf-8") as file:
            json.dump({"version": version, "files": entries}, file, indent=2)
            file.write("\n")
        staging.rename(root / version)
    finally:
        if staging.exists():
            shutil.rmtree(staging)
    print(f"Saved {len(entries)} file(s) to {root / version}")
    return 0


def saved_versions(home):
    root = storage(home)
    if root is None:
        return []
    return sorted(
        item for item in root.iterdir()
        if VERSION.fullmatch(item.name) and find_path(root, item.name, directory=True)
    )


def read_version(version):
    manifest = find_path(version, "manifest.json")
    snapshot_home = find_path(version, "home", directory=True)
    if manifest is None or snapshot_home is None:
        raise ValueError("Snapshot is missing its manifest or saved files.")
    with manifest.open(encoding="utf-8") as file:
        metadata = json.load(file)
    entries = metadata["files"]
    if metadata["version"] != version.name or not isinstance(entries, list) or not entries:
        raise ValueError("Invalid snapshot manifest.")
    return snapshot_home, entries


def verify_version(versions, name):
    if name == "latest" and versions:
        name = versions[-1].name
    version = next((item for item in versions if item.name == name), None)
    if version is None:
        raise ValueError("Snapshot not found. Run wsl-setup snapshot list.")
    snapshot_home, entries = read_version(version)
    errors = 0
    for entry in entries:
        path = find_path(snapshot_home, entry["path"])
        if path is None or copy_digest(path)[0] != entry["sha256"]:
            print(f"Missing or changed: {entry['path']}", file=sys.stderr)
            errors += 1
    if errors:
        return 1
    print(f"Verified {len(entries)} file(s) in {name}.")
    return 0


def snapshot_bytes(root, entry):
    if entry is None:
        return b""
    path = find_path(root, entry["path"])
    if path is None:
        raise ValueError(f"Missing saved file: {entry['path']}")
    buffer = io.BytesIO()
    if copy_digest(path, buffer)[0] != entry["sha256"]:
        raise ValueError(f"Checksum mismatch: {entry['path']}. Run wsl-setup snapshot verify.")
    return buffer.getvalue()


def display_line(line, style=""):
    # Keep control characters in saved content from issuing terminal commands.
    safe = "".join(
        char if char.isprintable() or char == "\t" else f"\\u{ord(char):04x}"
        for char in line
    )
    print(f"\033[{style}m{safe}\033[0m" if style else safe)


def diff_versions(versions, color):
    if len(versions) < 2:
        raise ValueError("Save at least two versions before running wsl-setup snapshot diff.")
    old, new = versions[-2:]
    old_root, old_records = read_version(old)
    new_root, new_records = read_version(new)
    old_index = {entry["path"]: entry for entry in old_records}
    new_index = {entry["path"]: entry for entry in new_records}
    use_color = color == "always" or (
        color == "auto" and sys.stdout.isatty()
        and "NO_COLOR" not in os.environ and os.environ.get("TERM") != "dumb"
    )
    print(f"Comparing {old.name} to {new.name}")
    changed = 0
    for name in sorted(old_index.keys() | new_index.keys()):
        before, after = old_index.get(name), new_index.get(name)
        old_bytes = snapshot_bytes(old_root, before)
        new_bytes = snapshot_bytes(new_root, after)
        old_mode = before["original_mode"] if before else None
        new_mode = after["original_mode"] if after else None
        if before and after and old_bytes == new_bytes and old_mode == new_mode:
            continue
        changed += 1
        print()
        label = "Added" if before is None else "Removed" if after is None else "Changed"
        display_line(f"{label}: {name}", "1" if use_color else "")
        if before and after and old_mode != new_mode:
            display_line(f"Mode: {old_mode} → {new_mode}")
        if old_bytes == new_bytes:
            continue
        try:
            if b"\x00" in old_bytes or b"\x00" in new_bytes:
                raise ValueError
            old_lines = io.StringIO(old_bytes.decode("utf-8")).readlines()
            new_lines = io.StringIO(new_bytes.decode("utf-8")).readlines()
        except ValueError:
            print("Binary or non-UTF-8 content changed.")
            continue
        lines = difflib.unified_diff(
            old_lines, new_lines,
            "/dev/null" if before is None else f"a/{name}",
            "/dev/null" if after is None else f"b/{name}",
        )
        for index, line in enumerate(lines):
            style = ""
            if use_color:
                style = "1" if index < 2 else {"@": "36", "+": "32", "-": "31"}.get(line[0], "")
            ends_with_newline = line.endswith("\n")
            display_line(line[:-1] if ends_with_newline else line, style)
            if not ends_with_newline:
                print(r"\ No newline at end of file")
    print(f"\n{changed} file(s) changed." if changed else "No changes.")
    return 0


def main():
    parser = argparse.ArgumentParser(prog="wsl-setup snapshot")
    commands = parser.add_subparsers(dest="command", required=True)
    saver = commands.add_parser("save", help="Save a private local version")
    saver.add_argument("--dry-run", action="store_true", help="Show counts without copying files")
    commands.add_parser("list", help="List saved versions")
    verifier = commands.add_parser("verify", help="Check a version against its saved checksums")
    verifier.add_argument("version", nargs="?", default="latest")
    differ = commands.add_parser("diff", help="Compare the two newest saved versions")
    differ.add_argument("--color", choices=("auto", "always", "never"), default="auto")
    args = sys.argv[1:]
    if not args or args == ["--dry-run"]:
        args = ["save", *args]
    options = parser.parse_args(args)
    home = Path.home().resolve()
    os.umask(0o077)
    try:
        if options.command == "save":
            return save(home, options.dry_run)
        versions = saved_versions(home)
        if options.command == "diff":
            return diff_versions(versions, options.color)
        if options.command == "verify":
            return verify_version(versions, options.version)
        print("\n".join(item.name for item in reversed(versions)) if versions else "No saved snapshots.")
        return 0
    except (OSError, ValueError, KeyError, TypeError) as exc:
        print(f"Snapshot error: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
