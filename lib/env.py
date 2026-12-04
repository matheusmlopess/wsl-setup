"""Keep named environments (enterprise, personal, aggregated...) apart and port between them.

Each environment is an encrypted archive at <profile repo>/envs/<name>/profile.tar.gpg
with its own key at ~/.local/state/wsl-setup/keys/<name>.key. The archive holds the
same files as a snapshot plus a private package overlay (inventory/*.txt). Every
command previews unless --apply is given, and nothing here commits or pushes.
"""

import argparse
from fnmatch import fnmatch
import hashlib
from io import BytesIO
import json
import os
from pathlib import Path, PurePosixPath
import re
import stat
import subprocess
import sys
import tarfile
import tempfile
from datetime import datetime, timezone

import merge
import profile
import snapshot


NAME = re.compile(r"[a-z][a-z0-9-]{0,31}")
LOCAL = "@local"
INVENTORY = ("packages-desired.txt", "npm-globals.txt", "python-globals.txt")
DEFAULT_POLICY = {
    # Memory of these Claude projects stays in the owning environment only.
    "private_memory": {"personal": ["*-repo-personal", "*-repo-personal-*"]},
    # Memory that came from these environments never enters the key's environment.
    "blocked_origins": {"personal": ["enterprise"]},
}


class Env:
    def __init__(self, name):
        self.name = name
        self.files = {}      # path -> {"data", "mode", "origin", "group"}
        self.inventory = {}  # file name -> bytes


# ---------------------------------------------------------------- local state

def state_dir(home):
    return snapshot.storage(home, create=True).parent


def config_dir(home):
    base = Path(os.environ.get("XDG_CONFIG_HOME") or home / ".config")
    return base / "wsl-setup"


def load_config(home):
    path = config_dir(home) / "env.json"
    config = {}
    if path.is_file():
        config = json.loads(path.read_text(encoding="utf-8"))
    for key, value in DEFAULT_POLICY.items():
        config.setdefault(key, value)
    return config


def save_json(path, data):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    profile.write_file(path, (json.dumps(data, indent=2, sort_keys=True) + "\n").encode(), 0o600)


def check_name(name):
    if not NAME.fullmatch(name or ""):
        raise ValueError(f"Invalid environment name: {name!r}. Use lowercase letters, digits and dashes.")
    return name


def this_env(home, config):
    name = config.get("this")
    if not name:
        raise ValueError("Name this machine first: wsl-setup env init NAME --repo-dir PATH")
    return name


def repo_dir(home, config, override=None):
    value = override or config.get("profile_repo")
    if not value:
        raise ValueError("Pass --repo-dir or run wsl-setup env init NAME --repo-dir PATH.")
    path = Path(value).expanduser().absolute()
    if not path.is_dir():
        raise ValueError(f"Profile checkout not found: {path}")
    return path


def key_file(home, name):
    return state_dir(home) / "keys" / f"{name}.key"


def find_key(home, name, override=None, *, for_write=False):
    if override:
        return profile.require_key(home, override)
    path = key_file(home, name)
    if not path.exists() and name == "enterprise" and not for_write:
        # Reading the legacy root profile with the single-profile key. Never used to write, because
        # on another machine profile.key may belong to a different environment.
        path = state_dir(home) / "profile.key"
    if not path.exists():
        raise ValueError(f"No key for {name}. Copy it to {key_file(home, name)} (mode 600) "
                         f"or create one with wsl-setup env keygen {name}.")
    return profile.require_key(home, path)


def archive_path(repo, name, *, for_write=False):
    path = repo / "envs" / name / profile.ARCHIVE
    if for_write or path.exists():
        return path
    legacy = repo / profile.ARCHIVE
    if name == "enterprise" and legacy.is_file():
        return legacy  # The profile committed before environments existed.
    return path


# ---------------------------------------------------------------- reading

def is_memory(path):
    parts = PurePosixPath(path).parts
    return parts[:2] == (".claude", "projects") or parts[:2] == (".codex", "memories")


def memory_project(path):
    parts = PurePosixPath(path).parts
    return parts[2] if parts[:2] == (".claude", "projects") and len(parts) > 2 else None


def local_env(home, config):
    """The live machine as an environment, without writing a snapshot."""
    name = this_env(home, config)
    origins = load_origins(home)
    env = Env(name)
    for group, paths in snapshot.selections(home).items():
        for path in sorted(paths):
            relative = path.relative_to(home).as_posix()
            buffer = BytesIO()
            _, info = snapshot.copy_digest(path, buffer)
            env.files[relative] = {"data": buffer.getvalue(), "mode": stat.S_IMODE(info.st_mode),
                                   "origin": origins.get(relative, name), "group": group}
    inventory = config_dir(home) / "inventory"
    for item in INVENTORY:
        found = snapshot.find_path(inventory, item) if inventory.is_dir() else None
        if found is not None:
            env.inventory[item] = found.read_bytes()
    return env


def read_archive(home, repo, name, key_override=None):
    path = archive_path(repo, name)
    env = Env(name)
    if not path.is_file():
        return env, False
    key = find_key(home, name, key_override)
    with tempfile.TemporaryDirectory(prefix="wsl-setup-env-") as d:
        work = Path(d)
        decrypted = work / "profile.tar"
        profile.gpg(key, work, ["--output", str(decrypted), "--decrypt", str(path)])
        with tarfile.open(decrypted, "r:") as tar:
            members = {}
            for member in tar:
                if not member.isfile() or member.name in members:
                    raise ValueError("Invalid archive member or duplicate path.")
                members[member.name] = member
            manifest = json.load(tar.extractfile(members.pop("manifest.json")))
            for entry in manifest["files"]:
                relative = PurePosixPath(entry["path"])
                if not profile.allowed(Path(relative)) or relative.as_posix() in env.files:
                    raise ValueError("Unexpected or duplicate profile path.")
                data = tar.extractfile(members.pop("home/" + relative.as_posix())).read()
                if hashlib.sha256(data).hexdigest() != entry["sha256"]:
                    raise ValueError("Profile file checksum mismatch.")
                env.files[relative.as_posix()] = {
                    "data": data, "mode": int(entry["original_mode"], 8) & 0o777,
                    "origin": entry.get("origin", name), "group": entry.get("group", ""),
                }
            for entry in manifest.get("inventory", []):
                if entry["name"] not in INVENTORY:
                    raise ValueError("Unexpected inventory file.")
                data = tar.extractfile(members.pop("inventory/" + entry["name"])).read()
                if hashlib.sha256(data).hexdigest() != entry["sha256"]:
                    raise ValueError("Inventory checksum mismatch.")
                env.inventory[entry["name"]] = data
            if members:
                raise ValueError("Profile contains unexpected files.")
    return env, True


def load(home, config, repo, name, keys):
    if name == LOCAL:
        return local_env(home, config)
    env, _ = read_archive(home, repo, check_name(name), keys.get(name))
    return env


# ---------------------------------------------------------------- policy

def boundary(env, target, config):
    """Drop memory the target environment must never hold. Returns dropped paths."""
    dropped = []
    private = config["private_memory"]
    blocked = config["blocked_origins"].get(target, [])
    for path in list(env.files):
        if not is_memory(path):
            continue
        project = memory_project(path)
        owner = next((owner for owner, patterns in private.items()
                      if project and any(fnmatch(project, p) for p in patterns)), None)
        if (owner and owner != target) or env.files[path]["origin"] in blocked:
            dropped.append(path)
            del env.files[path]
    return dropped


# ---------------------------------------------------------------- merging

def combine(target, sources, prefer=None):
    """Target plus what each source adds. Returns (result, report)."""
    result = Env(target.name)
    result.files = {path: dict(entry) for path, entry in target.files.items()}
    result.inventory = dict(target.inventory)
    report = {"create": [], "update": [], "conflicts": []}
    for source in sources:
        for path, entry in sorted(source.files.items()):
            current = result.files.get(path)
            if current is None:
                result.files[path] = dict(entry)
                report["create"].append((path, source.name))
                continue
            data, conflicts = merge.merge_file(path, current["data"], entry["data"], source.name,
                                               prefer_source=prefer == source.name)
            if data != current["data"]:
                current["data"] = data
                report["update"].append((path, source.name))
            report["conflicts"].extend((path, source.name, text) for text in conflicts)
        for item, data in sorted(source.inventory.items()):
            current = result.inventory.get(item, b"")
            merged, _ = merge.merge_inventory(current, data, source.name)
            if merged != current:
                result.inventory[item] = merged
                report["update" if current else "create"].append((f"inventory/{item}", source.name))
    return result, report


def print_report(report, dropped, label):
    for path, source in report["create"]:
        print(f"Create  {path}  (from {source})")
    for path, source in report["update"]:
        print(f"Append  {path}  (from {source})")
    for path, source in report.get("replace", []):
        print(f"Replace {path}  (with {source}'s copy)")
    for path, source, text in report["conflicts"]:
        print(f"Conflict {path}  ({source}): {text}")
    for path in dropped:
        print(f"Skip    {path}  (boundary policy)")
    replaced = f", {len(report['replace'])} replaced" if report.get("replace") else ""
    print(f"{label}: {len(report['create'])} new, {len(report['update'])} appended{replaced}, "
          f"{len(report['conflicts'])} conflict(s), {len(dropped)} skipped by policy.")


# ---------------------------------------------------------------- writing

def write_archive(home, repo, env, key):
    destination = archive_path(repo, env.name, for_write=True)
    destination.parent.mkdir(parents=True, exist_ok=True)
    version = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S.%fZ")
    with tempfile.TemporaryDirectory(prefix=".env-export-", dir=destination.parent) as d:
        work = Path(d)
        archive = work / "profile.tar"
        entries, inventory = [], []
        with tarfile.open(archive, "w") as tar:
            payloads = []
            for path, entry in sorted(env.files.items()):
                entries.append({"group": entry["group"], "path": path, "origin": entry["origin"],
                                "sha256": hashlib.sha256(entry["data"]).hexdigest(),
                                "bytes": len(entry["data"]), "original_mode": oct(entry["mode"])})
                payloads.append(("home/" + path, entry["data"]))
            for item, data in sorted(env.inventory.items()):
                inventory.append({"name": item, "sha256": hashlib.sha256(data).hexdigest()})
                payloads.append(("inventory/" + item, data))
            manifest = json.dumps({"format": 2, "env": env.name, "version": version,
                                   "files": entries, "inventory": inventory}, indent=2).encode()
            for name, data in [("manifest.json", manifest), *payloads]:
                header = tarfile.TarInfo(name)
                header.size, header.mode = len(data), 0o600
                tar.addfile(header, BytesIO(data))
        encrypted = work / profile.ARCHIVE
        profile.gpg(key, work, ["--cipher-algo", "AES256", "--output", str(encrypted),
                                "--symmetric", str(archive)])
        encrypted.replace(destination)
    print(f"Wrote {destination} ({len(entries)} file(s), {len(inventory)} inventory list(s)).")
    print(f"Review, then publish it yourself: git -C {repo} add -- envs/{env.name} && "
          f"git -C {repo} commit -m 'Update {env.name} environment' && git -C {repo} push")


def load_origins(home):
    path = config_dir(home) / "origins.json"
    return json.loads(path.read_text(encoding="utf-8")) if path.is_file() else {}


# ---------------------------------------------------------------- commands

def cmd_init(home, config, options):
    config["this"] = check_name(options.name)
    if options.repo_dir:
        config["profile_repo"] = str(repo_dir(home, config, options.repo_dir))
    save_json(config_dir(home) / "env.json", config)
    print(f"This machine is the {config['this']} environment. Profile checkout: "
          f"{config.get('profile_repo', 'not set')}")


def cmd_keygen(home, config, options):
    path = key_file(home, check_name(options.name))
    path.parent.mkdir(mode=0o700, exist_ok=True)
    if path.exists():
        raise ValueError(f"A key for {options.name} already exists: {path}. It was kept.")
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "w") as file:
        import secrets
        file.write(secrets.token_urlsafe(48) + "\n")
    print(f"Created key: {path}. Keep a separate secure copy; machines that read {options.name} need it.")


def cmd_list(home, config, options):
    repo = repo_dir(home, config, options.repo_dir)
    names = sorted(p.parent.name for p in (repo / "envs").glob(f"*/{profile.ARCHIVE}")) \
        if (repo / "envs").is_dir() else []
    if (repo / profile.ARCHIVE).is_file() and "enterprise" not in names:
        names.append("enterprise")
    if not names:
        print("No environments yet. Create one with wsl-setup env export NAME.")
    for name in names:
        path = archive_path(repo, name)
        when = subprocess.run(["git", "-C", str(repo), "log", "-1", "--format=%cs", "--",
                               str(path.relative_to(repo))], capture_output=True, text=True).stdout.strip()
        try:
            find_key(home, name)
            has_key = "key present"
        except (ValueError, OSError):
            has_key = "no key here"
        legacy = " (legacy root file)" if path.parent == repo else ""
        print(f"{name:<12} {path.stat().st_size:>8} bytes  committed {when or 'not yet'}  {has_key}{legacy}")
    print(f"This machine: {config.get('this', 'not named (wsl-setup env init NAME)')}")


def cmd_export(home, config, options):
    name = check_name(options.name)
    here = this_env(home, config)
    if name != here and not options.overwrite_other:
        raise ValueError(f"This machine is {here}. Exporting it as {name} would replace the {name} environment. "
                         f"To add this machine's settings to {name}, use: wsl-setup env merge @local --into {name}. "
                         "Pass --overwrite-other only if replacing it is what you want.")
    repo = repo_dir(home, config, options.repo_dir)
    key = find_key(home, name, options.key, for_write=True)
    env = local_env(home, config)
    env.name = name
    dropped = boundary(env, name, config)
    for path in dropped:
        print(f"Skip    {path}  (boundary policy)")
    if not options.apply:
        print(f"Would export {len(env.files)} file(s) and {len(env.inventory)} inventory list(s) "
              f"to {archive_path(repo, name, for_write=True)}. Add --apply.")
        return
    snapshot.save(home, False)
    write_archive(home, repo, env, key)


def cmd_diff(home, config, options):
    repo = repo_dir(home, config, options.repo_dir)
    keys = {options.a: options.key_a, options.b: options.key_b}
    left, right = (load(home, config, repo, n, keys) for n in (options.a, options.b))
    a, b = left.files, right.files
    only_a = sorted(set(a) - set(b))
    only_b = sorted(set(b) - set(a))
    changed = sorted(p for p in set(a) & set(b) if a[p]["data"] != b[p]["data"])
    for path in only_a:
        print(f"Only in {options.a}: {path}")
    for path in only_b:
        print(f"Only in {options.b}: {path}")
    for path in changed:
        print(f"Differs: {path}")
    for item in INVENTORY:
        keys_a = {k for line in left.inventory.get(item, b"").decode().splitlines() if (k := merge.inventory_key(line))}
        keys_b = {k for line in right.inventory.get(item, b"").decode().splitlines() if (k := merge.inventory_key(line))}
        for kind, value in sorted(keys_a - keys_b):
            print(f"Only in {options.a}: {item} {value}")
        for kind, value in sorted(keys_b - keys_a):
            print(f"Only in {options.b}: {item} {value}")
    print(f"{len(only_a)} only in {options.a}, {len(only_b)} only in {options.b}, {len(changed)} differ. "
          "Contents are not shown; they can hold credentials.")


def cmd_merge(home, config, options):
    repo = repo_dir(home, config, options.repo_dir)
    target_name = check_name(options.into)
    keys = dict(pair.split("=", 1) for pair in options.key or [])
    sources = [load(home, config, repo, name, keys) for name in options.sources]
    if target_name in options.sources:
        raise ValueError("The target cannot also be a source.")
    target, exists = read_archive(home, repo, target_name, keys.get(target_name))
    dropped = boundary(target, target_name, config)
    for source in sources:
        dropped += [path for path in boundary(source, target_name, config) if path not in dropped]
    result, report = combine(target, sources, options.prefer)
    print_report(report, dropped, f"{'Update' if exists else 'New'} {target_name}")
    if options.apply:
        write_archive(home, repo, result, find_key(home, target_name, keys.get(target_name), for_write=True))
    else:
        print("Preview only. Add --apply to write the encrypted archive.")


def cmd_apply(home, config, options):
    repo = repo_dir(home, config, options.repo_dir)
    name = check_name(options.name)
    here = this_env(home, config)
    source, exists = read_archive(home, repo, name, options.key)
    if not exists:
        raise ValueError(f"No {name} environment in {repo}.")
    dropped = boundary(source, here, config)
    local = local_env(home, config)
    if options.mode == "replace":
        result = Env(here)
        result.files = {p: dict(e) for p, e in local.files.items()}
        result.inventory = dict(local.inventory)
        report = {"create": [], "update": [], "replace": [], "conflicts": []}
        for path, entry in source.files.items():
            if path not in result.files:
                report["create"].append((path, name))
            elif result.files[path]["data"] != entry["data"]:
                report["replace"].append((path, name))
            result.files[path] = dict(entry)
        for item, data in source.inventory.items():
            if result.inventory.get(item) != data:
                report["replace"].append((f"inventory/{item}", name))
            result.inventory[item] = data
    else:
        result, report = combine(local, [source], options.prefer)
    print_report(report, dropped, f"Apply {name} to this machine ({options.mode})")
    if not options.apply:
        print("Preview only. Add --apply to write these files (a snapshot is saved first).")
        return
    if not report["create"] and not report["update"] and not report.get("replace"):
        return
    snapshot.save(home, False)
    origins = load_origins(home)
    for path, entry in result.files.items():
        before = local.files.get(path)
        if before is not None and before["data"] == entry["data"]:
            continue
        profile.write_file(profile.destination(home, Path(path)), entry["data"], entry["mode"] or 0o600)
        if before is None and entry["origin"] != here:
            origins[path] = entry["origin"]
    inventory = config_dir(home) / "inventory"
    for item, data in result.inventory.items():
        if local.inventory.get(item) != data:
            inventory.mkdir(mode=0o700, parents=True, exist_ok=True)
            profile.write_file(inventory / item, data, 0o600)
    save_json(config_dir(home) / "origins.json", origins)
    print("Done. Run wsl-setup setup --dry-run to see tools the overlay adds, then restart your shell.")


def main():
    parser = argparse.ArgumentParser(prog="wsl-setup env", description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command", required=True)

    def add(name, help_text, func):
        command = sub.add_parser(name, help=help_text)
        command.set_defaults(func=func)
        command.add_argument("--repo-dir", help="Private profile checkout (default: set by env init)")
        return command

    init = add("init", "Name this machine's environment and remember the profile checkout", cmd_init)
    init.add_argument("name")
    keygen = add("keygen", "Create the key for an environment", cmd_keygen)
    keygen.add_argument("name")
    add("list", "List environments in the profile checkout", cmd_list)
    export = add("export", "Save this machine as an environment", cmd_export)
    export.add_argument("name")
    export.add_argument("--key")
    export.add_argument("--overwrite-other", action="store_true",
                        help="Allow exporting this machine under another environment's name")
    export.add_argument("--apply", action="store_true")
    diff = add("diff", f"Compare two environments ({LOCAL} = this machine), paths only", cmd_diff)
    diff.add_argument("a")
    diff.add_argument("b")
    diff.add_argument("--key-a")
    diff.add_argument("--key-b")
    merger = add("merge", "Add what the sources have and the target lacks", cmd_merge)
    merger.add_argument("sources", nargs="+")
    merger.add_argument("--into", required=True)
    merger.add_argument("--prefer", help="Source whose value wins in conflicts")
    merger.add_argument("--key", action="append", metavar="ENV=PATH", help="Key path for one environment")
    merger.add_argument("--apply", action="store_true")
    apply = add("apply", "Bring an environment onto this machine", cmd_apply)
    apply.add_argument("name")
    apply.add_argument("--mode", choices=("append", "replace"), default="append")
    apply.add_argument("--prefer", help="Set to the environment name to let its values win conflicts")
    apply.add_argument("--key")
    apply.add_argument("--apply", action="store_true")

    options = parser.parse_args()
    os.umask(0o077)
    try:
        if os.geteuid() == 0:
            raise ValueError("Run as the account that owns the profile.")
        home = Path.home().resolve()
        options.func(home, load_config(home), options)
    except (OSError, ValueError, KeyError, TypeError, tarfile.TarError, subprocess.CalledProcessError,
            json.JSONDecodeError) as error:
        print(f"Environment error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
