#!/usr/bin/env python3
"""Inspect local ShellBento backups without restoring, extracting or deleting them."""

import argparse
from contextlib import contextmanager
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import re
import stat
import sys
import time

MAX_ITEMS = 5000
MAX_PAYLOAD = 1024 * 1024
STAMP = r"[0-9]{8}_[0-9]{6}"
GUID = r"[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}"
BALANCED = "381b4222-f694-41f0-9685-ff5bb260df2e"
KINDS = (
    (r"tuned\.[A-Za-z0-9]{6}", "tuned", True, True),
    (r"finder\.[A-Za-z0-9]{6}", "finder", True, True),
    (r"sqm\.[A-Za-z0-9]{6}", "sqm", True, True),
    (r"power-[0-9a-fA-F]{32}\.json", "windows_power", False, True),
    (rf"sysctl-optimizer-backup-{STAMP}-[0-9]+", "kernel_optimizer", True, False),
    (rf"nginx_{STAMP}(?:\.bin|\.conf|\.service|_config\.tar\.gz)", "nginx", False, False),
    (rf"[A-Za-z0-9._-]{{1,128}}_config_{STAMP}_[0-9]+\.tar\.gz", "system_config", False, False),
)


class BackupError(Exception):
    """Bad, unavailable, ambiguous or unsupported backup."""


@contextmanager
def directory(path, parent_fd=None):
    flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
    fd = os.open(path, flags, dir_fd=parent_fd)
    try:
        yield fd
    finally:
        os.close(fd)


@contextmanager
def root_directory(path):
    # Resolve no component through a symlink, including a symlinked ancestor.
    location = Path(path).absolute()
    if len(location.parts) <= 1 or location.anchor != "/" or ".." in location.parts:
        raise BackupError("use an explicit backup directory, without '..'")
    fd = os.open("/", os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        for component in location.parts[1:]:
            following = os.open(
                component, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=fd
            )
            os.close(fd)
            fd = following
        yield fd
    finally:
        os.close(fd)


def same_inode(a, b):
    return (a.st_dev, a.st_ino) == (b.st_dev, b.st_ino)


def read_payload(parent_fd, name, limit=MAX_PAYLOAD, expected=None):
    original = os.stat(name, dir_fd=parent_fd, follow_symlinks=False)
    if (
        not stat.S_ISREG(original.st_mode)
        or original.st_nlink != 1
        or original.st_size > limit
        or (expected is not None and not same_inode(original, expected))
    ):
        raise BackupError(f"invalid, linked or oversized payload: {name}")
    fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=parent_fd)
    with os.fdopen(fd, "rb") as stream:
        started = os.fstat(stream.fileno())
        if not stat.S_ISREG(started.st_mode) or started.st_nlink != 1 or not same_inode(original, started):
            raise BackupError(f"payload changed while opening: {name}")
        content = stream.read(limit + 1)
        ended = os.fstat(stream.fileno())
    if (
        len(content) > limit
        or started.st_size != len(content)
        or ended.st_size != started.st_size
        or ended.st_mtime_ns != started.st_mtime_ns
        or ended.st_ctime_ns != started.st_ctime_ns
    ):
        raise BackupError(f"payload changed or exceeds limit: {name}")
    return content


def classify(name):
    for pattern, kind, is_directory, has_preview in KINDS:
        if re.fullmatch(pattern, name):
            return kind, is_directory, has_preview
    return None


def lookup(fd, name):
    known = classify(name)
    if known is None:
        return None
    info = os.stat(name, dir_fd=fd, follow_symlinks=False)
    kind, is_directory, has_preview = known
    test = stat.S_ISDIR if is_directory else stat.S_ISREG
    if not test(info.st_mode):
        raise BackupError("unexpected file type (including symbolic links)")
    return kind, has_preview, info


def candidate(root, name, located, older_than_days, now):
    kind, has_preview, info = located
    return {
        "root": str(Path(root).absolute()),
        "id": name,
        "kind": kind,
        "support": "structured_preview" if has_preview else "inventory_only",
        "modified_at": datetime.fromtimestamp(info.st_mtime, timezone.utc).isoformat(),
        "older_than_threshold": (
            now - info.st_mtime >= older_than_days * 86400 if older_than_days is not None else None
        ),
    }


def inventory(roots, older_than_days, now):
    backups, skipped = [], []
    for root in roots:
        with root_directory(root) as fd, os.scandir(fd) as entries:
            for index, entry in enumerate(entries):
                if index >= MAX_ITEMS:
                    raise BackupError(f"backup directory exceeds {MAX_ITEMS} entries")
                if not classify(entry.name):
                    continue
                try:
                    located = lookup(fd, entry.name)
                    backups.append(candidate(root, entry.name, located, older_than_days, now))
                except (OSError, BackupError):
                    skipped.append({"root": str(Path(root).absolute()), "id": entry.name})
    return (
        sorted(backups, key=lambda row: (row["modified_at"], row["root"], row["id"]), reverse=True),
        sorted(skipped, key=lambda row: (row["root"], row["id"])),
    )


def identifier(value, pattern, label):
    if not isinstance(value, str) or not re.fullmatch(pattern, value):
        raise BackupError(f"invalid {label} value")
    return value


def single_value(content, pattern, label):
    return identifier(re.sub(r"\n\Z", "", content.decode("ascii")), pattern, label)


def strict_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise BackupError("duplicate Windows power backup field")
        result[key] = value
    return result


def difference(fd, name, kind, info):
    if kind == "windows_power":
        raw = read_payload(fd, name, 4096, info)
        payload = json.loads(raw.decode("utf-8-sig"), object_pairs_hook=strict_object)
        if not isinstance(payload, dict) or payload.get("kind") != "power":
            raise BackupError("invalid Windows power backup kind")
        before = identifier(payload.get("before"), GUID, "prior GUID").lower()
        after = identifier(payload.get("after"), GUID, "saved GUID").lower()
        if after != BALANCED:
            raise BackupError("unexpected Windows power-plan target")
        return {"setting": "power_plan", "before": before, "after": after, "changed": before != after}
    with directory(name, fd) as backup_fd:
        if not same_inode(info, os.fstat(backup_fd)):
            raise BackupError("backup changed while opening")
        if kind == "sqm":
            before = read_payload(backup_fd, "before")
            after = read_payload(backup_fd, "after")
            queue = single_value(read_payload(backup_fd, "queue", 128), r"[A-Za-z0-9_]{1,64}", "queue")
            # UCI backup files may contain private values. Never print their contents.
            return {
                "setting": "sqm_configuration",
                "queue": queue,
                "changed": before != after,
                "contents_redacted": True,
            }
        pattern = r"[A-Za-z0-9_-]{1,128}" if kind == "tuned" else r"(?:unset|0|1)"
        before = single_value(read_payload(backup_fd, "before", 256), pattern, "before")
        after = single_value(read_payload(backup_fd, "after", 256), pattern, "after")
        if kind == "finder" and (before not in {"unset", "0"} or after != "1"):
            raise BackupError("unexpected Finder path bar transition")
        return {
            "setting": "tuned_profile" if kind == "tuned" else "finder_path_bar",
            "before": before,
            "after": after,
            "changed": before != after,
        }


def inspect(roots, command, name, older_than_days, now):
    if classify(name) is None:
        raise BackupError("use a recognized backup ID, not a path")
    match = None
    # Do not resolve ambiguous IDs by guessing which backup root is authoritative.
    for root in roots:
        with root_directory(root) as fd:
            try:
                located = lookup(fd, name)
            except FileNotFoundError:
                continue
            if match is not None:
                raise BackupError("backup ID is ambiguous; select a single --root")
            match = (root, located[2])
    if match is None:
        raise BackupError("backup ID not found in the selected roots")
    root, original = match
    with root_directory(root) as fd:
        located = lookup(fd, name)
        kind, supported, info = located
        if not same_inode(original, info):
            raise BackupError("backup changed since discovery")
        report = {"backup": candidate(root, name, located, older_than_days, now)}
        if not supported:
            report["note"] = "Inventory only: source tool format has no structured rollback preview."
            return report, 3
        report["difference"] = difference(fd, name, kind, info)
    if command == "preview":
        report["preview"] = {
            "operation": "would_restore_previous_setting",
            "performed": False,
            "current_state_checked": False,
            "requires_source_tool": True,
        }
        report["note"] = (
            "Offline preview only. Recheck current state and source-tool eligibility before manual rollback."
        )
    return report, 0


def render(report):
    print(f"🔒 ShellBento rollback center · {report['mode']} (read-only)")
    records = report.get("backups", [report["backup"]] if "backup" in report else [])
    for item in records:
        age = " · older than threshold" if item["older_than_threshold"] else ""
        root = json.dumps(item["root"])
        print(f"📦 {item['id']} · {item['kind']} · {item['support']} · {item['modified_at']}{age} · {root}")
    if not records:
        print("No recognized backups found in the selected directories.")
    for item in report.get("skipped", []):
        print(f"⚠️ Skipped unsafe or inaccessible backup: {item['id']} · {json.dumps(item['root'])}")
    delta = report.get("difference")
    if delta:
        if delta.get("contents_redacted"):
            state = "changed" if delta["changed"] else "unchanged"
            print(f"🔎 SQM {delta['queue']}: {state} (configuration contents withheld)")
        else:
            start, end = ("after", "before") if "preview" in report else ("before", "after")
            print(f"🔎 {delta['setting']}: {delta[start]} -> {delta[end]}")
    if "note" in report:
        print(report["note"])


def days(value):
    try:
        parsed = int(value)
    except ValueError as error:
        raise argparse.ArgumentTypeError("must be an integer from 0 to 36500") from error
    if not 0 <= parsed <= 36500:
        raise argparse.ArgumentTypeError("must be an integer from 0 to 36500")
    return parsed


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", required=True, action="append", metavar="DIR", help="existing local backup directory (repeatable)")
    parser.add_argument("--format", choices=("text", "json"), default="text")
    parser.add_argument("--older-than-days", type=days, metavar="N", help="flag old entries, never delete them")
    parser.add_argument("mode", choices=("list", "diff", "preview"))
    parser.add_argument("id", metavar="ID", nargs="?")
    args = parser.parse_args(argv)
    if (args.mode == "list") != (args.id is None):
        parser.error("list takes no ID; diff and preview require an ID")
    flags = ("O_DIRECTORY", "O_NOFOLLOW", "O_NONBLOCK")
    if (not all(hasattr(os, flag) for flag in flags) or os.open not in os.supports_dir_fd
            or os.scandir not in os.supports_fd or os.stat not in os.supports_follow_symlinks):
        parser.error("a POSIX environment with no-follow directory descriptor support is required")
    roots = list(dict.fromkeys(str(Path(path).absolute()) for path in args.root))
    report = {"schema_version": 1, "mode": args.mode, "read_only": True}
    try:
        if args.mode == "list":
            backups, skipped = inventory(roots, args.older_than_days, time.time())
            report.update(backups=backups, skipped=skipped, older_than_days=args.older_than_days)
            result = 0
        else:
            details, result = inspect(roots, args.mode, args.id, args.older_than_days, time.time())
            report.update(details)
    except OSError as error:
        print(f"Rollback center: cannot safely inspect backup (OS error {error.errno}).", file=sys.stderr)
        return 2
    except (BackupError, ValueError, OverflowError, RecursionError) as error:
        # Avoid displaying untrusted payload contents in parser exceptions.
        reason = str(error) if isinstance(error, BackupError) else "invalid backup data"
        print(f"Rollback center: {reason}.", file=sys.stderr)
        return 2
    if args.format == "json":
        print(json.dumps(report, allow_nan=False, sort_keys=True))
    else:
        render(report)
    return result


if __name__ == "__main__":
    sys.exit(main())
