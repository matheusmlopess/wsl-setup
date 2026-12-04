"""Append-only merges between environment profiles.

Every function is pure: it takes bytes and returns new bytes plus a list of
conflicts. A target never loses content. What a source adds is placed in a
marked block per source environment, and running the same merge again replaces
that block instead of growing the file.
"""

import difflib
import json
import re
from pathlib import PurePosixPath


def _markers(env, style):
    if style == "md":
        return (f"<!-- >>> wsl-setup merge: from {env} >>> -->",
                f"<!-- <<< wsl-setup merge: from {env} <<< -->")
    return (f"# >>> wsl-setup merge: from {env} >>>",
            f"# <<< wsl-setup merge: from {env} <<<")


def _is_marker(line):
    text = line.strip()
    return ("wsl-setup merge: from " in text
            and (text.startswith("# >>>") or text.startswith("# <<<")
                 or text.startswith("<!-- >>>") or text.startswith("<!-- <<<")))


def split_block(lines, env, style):
    """Remove the block an earlier merge from env added; return the lines and where it was."""
    start, end = _markers(env, style)
    out, inside, at = [], False, None
    for line in lines:
        text = line.strip()
        if text == start and not inside:
            inside, at = True, len(out)
        elif text == end and inside:
            inside = False
        elif not inside:
            out.append(line)
    return out, at


def place_block(base, at, block):
    """Put the block back where it was, so reruns and other sources' blocks stay in place."""
    if at is not None:
        return [*base[:at], *block, *base[at:]]
    while base and not base[-1].strip():
        base = base[:-1]
    return [*base, "", *block] if base else list(block)


def _decode(data):
    try:
        return data.decode("utf-8")
    except UnicodeDecodeError:
        return None


def _join(lines):
    return ("\n".join(lines) + "\n") if lines else ""


def _section_header(lines, index):
    for line in reversed(lines[:index]):
        text = line.strip()
        if text.startswith("[") and text.endswith("]"):
            return line
    return None


SHELL_VAR = re.compile(r"^\s*(?:export\s+|readonly\s+|declare\s+(?:-\w+\s+)*)?([A-Za-z_][A-Za-z0-9_]*)=(.*)$")
SHELL_ALIAS = re.compile(r"^\s*alias\s+([^=\s]+)=")
INI_KEY = re.compile(r"^\s*([A-Za-z0-9][A-Za-z0-9.-]*)\s*=")


def setting_key(line, ini, section):
    """The setting a line assigns, if any. Lines that extend a variable ($PATH) are additive."""
    if ini:
        match = INI_KEY.match(line)
        return (section, match.group(1).lower()) if match else None
    match = SHELL_ALIAS.match(line)
    if match:
        return ("alias", match.group(1))
    match = SHELL_VAR.match(line)
    if match and f"${match.group(1)}" not in match.group(2) and f"${{{match.group(1)}" not in match.group(2):
        return ("variable", match.group(1))
    return None


def _settings(lines, ini):
    found, section = {}, None
    for line in lines:
        text = line.strip()
        if ini and text.startswith("[") and text.endswith("]"):
            section = text.lower()
            continue
        key = setting_key(line, ini, section)
        if key:
            found.setdefault(key, set()).add(text)
    return found


def _describe(key):
    scope, name = key
    if scope in ("alias", "variable"):
        return f"{scope} {name}"
    return f"{scope or ''} {name}".strip()


def merge_lines(target, source, env, *, ini=False, prefer_source=False):
    """Append what the source has and the target lacks.

    Hunks the target lacks go inside the source's block. A conflict is the same
    setting (shell variable, alias, or Git key in the same section) with a
    different value: the target keeps its value unless prefer_source is set, in
    which case the source line is appended and wins, since shells and Git read
    top to bottom. Values are never printed, because they can be credentials.
    """
    target_text, source_text = _decode(target), _decode(source)
    if target_text is None or source_text is None:
        return target, ["binary content"]
    base, at = split_block(target_text.splitlines(), env, "hash")
    theirs = [line for line in source_text.splitlines() if not _is_marker(line)]
    mine = _settings(base, ini)
    have = {line.strip() for line in base}
    present = "\n" + "\n".join(base) + "\n"
    hunks, conflicts = [], []
    matcher = difflib.SequenceMatcher(None, base, theirs, autojunk=False)
    for tag, _, _, j1, j2 in matcher.get_opcodes():
        if tag not in ("insert", "replace"):
            continue
        chunk = theirs[j1:j2]
        if "\n" + "\n".join(chunk) + "\n" in present:
            continue
        section = _section_header(theirs, j1)
        section = section.strip().lower() if section else None
        kept = []
        for line in chunk:
            text = line.strip()
            if ini and text.startswith("[") and text.endswith("]"):
                section = text.lower()
            key = setting_key(line, ini, section)
            if key in mine and text not in mine[key]:
                conflicts.append(f"{_describe(key)} is set differently in target and {env}")
                if not prefer_source:
                    continue
            kept.append(line)
        if all(not line.strip() or line.strip() in have for line in kept):
            continue
        if ini and not kept[0].strip().startswith("["):
            header = _section_header(theirs, j1)
            if header is not None:
                kept = [header, *kept]
        hunks.append(kept)
    if not hunks:
        return (target if at is None else _join(base).encode()), conflicts
    body = [line for chunk in hunks for line in chunk]
    # Edge blank lines depend on how the diff aligned; dropping them keeps reruns byte-identical.
    while body and not body[0].strip():
        body.pop(0)
    while body and not body[-1].strip():
        body.pop()
    start, end = _markers(env, "hash")
    return _join(place_block(base, at, [start, *body, end])).encode(), conflicts


def merge_markdown(target, source, env):
    target_text, source_text = _decode(target), _decode(source)
    if target_text is None or source_text is None:
        return target, ["binary content"]
    base, at = split_block(target_text.splitlines(), env, "md")
    theirs = [line for line in source_text.splitlines() if not _is_marker(line)]
    body = "\n".join(theirs).strip()
    if not body or body in "\n".join(base):
        return (target if at is None else _join(base).encode()), []
    start, end = _markers(env, "md")
    return _join(place_block(base, at, [start, f"## From {env}", "", *theirs, end])).encode(), []


def _deep_merge(target, source, path, prefer_source, conflicts):
    if isinstance(target, dict) and isinstance(source, dict):
        result = dict(target)
        for key, value in source.items():
            if key in result:
                result[key] = _deep_merge(result[key], value, f"{path}.{key}", prefer_source, conflicts)
            else:
                result[key] = value
        return result
    if isinstance(target, list) and isinstance(source, list):
        seen = {json.dumps(item, sort_keys=True) for item in target}
        merged = list(target)
        for item in source:
            key = json.dumps(item, sort_keys=True)
            if key not in seen:
                seen.add(key)
                merged.append(item)
        return merged
    if target != source:
        conflicts.append(f"{path or '.'}: target {json.dumps(target)[:40]} vs source {json.dumps(source)[:40]}")
        return source if prefer_source else target
    return target


def merge_json(target, source, env, *, prefer_source=False):
    try:
        mine, theirs = json.loads(target), json.loads(source)
    except (ValueError, UnicodeDecodeError):
        return target, ["not valid JSON on one side"]
    conflicts = []
    merged = _deep_merge(mine, theirs, "", prefer_source, conflicts)
    return (json.dumps(merged, indent=2) + "\n").encode(), conflicts


def inventory_key(line):
    """Identity of a manifest line: the feature for packages, the package for tools."""
    fields = line.split()
    if not fields or fields[0].startswith("#"):
        return None
    if len(fields) >= 3:
        return ("package", fields[1])
    return ("tool", fields[0].split(":", 1)[0])


def merge_inventory(target, source, env):
    target_text, source_text = _decode(target) or "", _decode(source) or ""
    base, at = split_block(target_text.splitlines(), env, "hash")
    known = {key for line in base if (key := inventory_key(line))}
    added = []
    for line in source_text.splitlines():
        key = inventory_key(line)
        if key and key not in known and not _is_marker(line):
            known.add(key)
            added.append(line)
    if not added:
        return (target if at is None else _join(base).encode()), []
    start, end = _markers(env, "hash")
    return _join(place_block(base, at, [start, *added, end])).encode(), []


INI_FILES = {".gitconfig"}


def kind(path):
    path = PurePosixPath(path)
    if path.suffix == ".json":
        return "json"
    if path.suffix == ".md":
        return "markdown"
    if path.suffix == ".toml":
        return "opaque"
    return "lines"


def merge_file(path, target, source, env, *, prefer_source=False):
    """Return (merged bytes, conflicts) for one path present on both sides."""
    if target == source:
        return target, []
    file_kind = kind(path)
    if file_kind == "json":
        return merge_json(target, source, env, prefer_source=prefer_source)
    if file_kind == "markdown":
        return merge_markdown(target, source, env)
    if file_kind == "lines":
        return merge_lines(target, source, env, ini=PurePosixPath(path).name in INI_FILES,
                           prefer_source=prefer_source)
    if prefer_source:
        return source, [f"whole file taken from {env}"]
    return target, [f"differs from {env}; target kept (no merge rule for this type)"]
