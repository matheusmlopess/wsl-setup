"""Export and restore encrypted workstation profiles."""

import argparse
import hashlib
from io import BytesIO
import json
import os
from pathlib import Path
import secrets
import stat
import subprocess
import sys
import tarfile
import tempfile

import snapshot


ARCHIVE = "profile.tar.gpg"


def key_path(home):
    return snapshot.storage(home, create=True).parent / "profile.key"


def keygen(home):
    key = key_path(home)
    fd = os.open(key, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "w") as file:
        file.write(secrets.token_urlsafe(48) + "\n")
    print(f"Created key: {key}. Keep a separate secure copy for new instances.")


def require_key(home, path):
    key = Path(path).expanduser() if path else home / ".local/state/wsl-setup/profile.key"
    info = key.lstat()
    if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
        raise ValueError("The key must be a regular file owned by this user with mode 600.")
    return key.absolute()


def gpg(key, work, args):
    gnupg = work / "gnupg"
    gnupg.mkdir(mode=0o700, exist_ok=True)
    subprocess.run([
        "gpg", "--no-options", "--homedir", str(gnupg), "--batch", "--quiet", "--no-symkey-cache",
        "--pinentry-mode", "loopback", "--passphrase-file", str(key), *args,
    ], check=True)


def export(home, key, destination):
    versions = snapshot.saved_versions(home)
    if not versions:
        raise ValueError("Save a snapshot before exporting a profile.")
    version = versions[-1]
    source, entries = snapshot.read_version(version)
    destination = Path(destination).expanduser().absolute()
    if destination.name != ARCHIVE or destination == key or (destination.exists() and destination.samefile(key)):
        raise ValueError(f"Choose a destination named {ARCHIVE}, separate from the key.")
    if not destination.parent.is_dir():
        raise ValueError("Create the destination directory first.")
    if destination.is_symlink() or (destination.exists() and not destination.is_file()):
        raise ValueError("The export destination must be a regular file.")
    with tempfile.TemporaryDirectory(prefix=".profile-export-", dir=destination.parent) as d:
        work = Path(d)
        archive = work / "profile.tar"
        with tarfile.open(archive, "w") as tar:
            tar.add(version / "manifest.json", "manifest.json", recursive=False)
            for entry in entries:
                payload = snapshot.snapshot_bytes(source, entry)
                header = tarfile.TarInfo("home/" + entry["path"])
                header.size = len(payload)
                header.mode = 0o600
                tar.addfile(header, BytesIO(payload))
        encrypted = work / ARCHIVE
        gpg(key, work, ["--cipher-algo", "AES256", "--output", str(encrypted), "--symmetric", str(archive)])
        encrypted.replace(destination)
    print(f"Exported {version.name} to {destination}")


def allowed(relative):
    parts = relative.parts
    if relative.is_absolute() or not parts or ".." in parts:
        return False
    name = relative.as_posix()
    if name in (*snapshot.DOTFILES, *snapshot.CLAUDE_FILES, *snapshot.CODEX_FILES):
        return True
    return (
        len(parts) >= 3 and parts[:2] in (
            (".claude", "rules"), (".codex", "memories"), (".codex", "rules")
        ) and relative.suffix == (".rules" if parts[:2] == (".codex", "rules") else ".md")
        and all(not part.startswith(".") for part in parts[2:])
        or len(parts) >= 5 and parts[:2] == (".claude", "projects")
        and parts[3] == "memory" and relative.suffix == ".md"
        and all(not part.startswith(".") for part in parts[2:])
    )


def load_archive(archive):
    result = []
    with tarfile.open(archive, "r:") as tar:
        members = {}
        for member in tar:
            if not member.isfile() or member.name in members:
                raise ValueError("Invalid archive member or duplicate path.")
            members[member.name] = member
        manifest = json.load(tar.extractfile(members.pop("manifest.json")))
        seen = set()
        for entry in manifest["files"]:
            relative = Path(entry["path"])
            if not allowed(relative) or relative in seen:
                raise ValueError("Unexpected or duplicate profile path.")
            seen.add(relative)
            data = tar.extractfile(members.pop("home/" + relative.as_posix())).read()
            if hashlib.sha256(data).hexdigest() != entry["sha256"]:
                raise ValueError("Profile file checksum mismatch.")
            mode = int(entry["original_mode"], 8)
            if not 0 <= mode <= 0o777:
                raise ValueError("Invalid profile file mode.")
            result.append((relative, data, mode))
        if members or not result:
            raise ValueError("Profile contains unexpected files or is empty.")
    return result


def destination(home, relative):
    current = home
    for part in relative.parts[:-1]:
        current /= part
        if current.is_symlink() or (current.exists() and not current.is_dir()):
            raise ValueError(f"Profile path crosses a symlink or non-directory: {current}")
    target = current / relative.name
    if target.is_symlink() or (target.exists() and not target.is_file()):
        raise ValueError(f"Profile target must be a regular file: {target}")
    return target


def write_file(target, data, mode):
    target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(prefix=".profile-", dir=target.parent)
    temporary = Path(name)
    try:
        with os.fdopen(fd, "wb") as file:
            file.write(data)
            # Configs may contain credentials. Keep restored files private.
            os.fchmod(file.fileno(), mode & 0o700)
        temporary.replace(target)
    finally:
        temporary.unlink(missing_ok=True)


def restore(home, key, options):
    with tempfile.TemporaryDirectory(prefix="wsl-setup-profile-") as d:
        work = Path(d)
        if options.repo:
            checkout = work / "repo"
            subprocess.run([
                "git", "-c", "protocol.ext.allow=never", "clone",
                "--quiet", "--depth", "1", "--", options.repo, str(checkout),
            ], check=True)
            encrypted = snapshot.find_path(checkout, ARCHIVE)
            if encrypted is None:
                raise ValueError(f"The repository is missing {ARCHIVE}.")
        else:
            encrypted = Path(options.archive).expanduser().absolute()
        decrypted = work / "profile.tar"
        gpg(key, work, ["--output", str(decrypted), "--decrypt", str(encrypted)])
        files = load_archive(decrypted)

    changes = []
    for relative, data, mode in files:
        target = destination(home, relative)
        if not target.exists() or target.read_bytes() != data:
            changes.append((relative, data, mode, target.exists()))
    print(f"Profile contains {len(files)} file(s). {len(changes)} file(s) would change.")
    for relative, _, _, exists in changes:
        print(f"{'Replace' if exists else 'Create'} {relative}")
    if not options.apply or not changes:
        return
    if any(exists for _, _, _, exists in changes):
        snapshot.save(home, False)
    for relative, data, mode, _ in changes:
        write_file(destination(home, relative), data, mode)
    print(f"Restored {len(changes)} file(s). Restart your shell and CLI sessions.")


def main():
    parser = argparse.ArgumentParser(prog="wsl-setup profile")
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("keygen", help="Create a local encryption key")
    exporter = sub.add_parser("export", help="Encrypt the latest local snapshot")
    exporter.add_argument("destination")
    exporter.add_argument("--key")
    restorer = sub.add_parser("restore", help="Preview or apply an encrypted profile")
    source = restorer.add_mutually_exclusive_group(required=True)
    source.add_argument("--repo")
    source.add_argument("--archive")
    restorer.add_argument("--key")
    restorer.add_argument("--apply", action="store_true")
    options = parser.parse_args()
    os.umask(0o077)
    try:
        if os.geteuid() == 0:
            raise ValueError("Run as the account that owns the profile.")
        home = Path.home().resolve()
        if options.command == "keygen":
            keygen(home)
        elif options.command == "export":
            export(home, require_key(home, options.key), options.destination)
        else:
            restore(home, require_key(home, options.key), options)
    except (OSError, ValueError, KeyError, TypeError, tarfile.TarError, subprocess.CalledProcessError) as error:
        print(f"Profile error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
