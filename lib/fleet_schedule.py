"""Opt-in, local scheduling state for ShellBento's fixed read-only fleet collector."""

import argparse
import concurrent.futures
import datetime
import hashlib
import json
import os
from pathlib import Path
import shutil
import stat
import sys
import tempfile
import time

# A preview should not write bytecode into the checkout.
sys.dont_write_bytecode = True
import fleet_inspect as fleet

DEFAULTS = {"jobs": 3, "timeout": 12, "disk_warn": 90, "memory_warn": 90,
            "confirm_runs": 2, "max_gap_minutes": 90}
LIMITS = {"jobs": (1, 8), "timeout": (3, 60), "disk_warn": (1, 100),
          "memory_warn": (1, 100), "confirm_runs": (1, 5), "max_gap_minutes": (1, 1440)}
STATE_LIMIT = 256 * 1024
HISTORY_LIMIT = 128
FILENAME = "fleet-state.json"


def setup(path):
    data = fleet.local_json(path)
    required = {"schema_version", "inventory", "group", "state_dir"}
    if (not isinstance(data, dict) or not required.issubset(data) or set(data) - required - set(DEFAULTS)
            or type(data["schema_version"]) is not int or data["schema_version"] != 1):
        raise ValueError("expected a v1 config with inventory, group and state_dir")
    if not fleet.valid_token(data["group"]):
        raise ValueError("group must be a simple inventory group name")
    for key in ("inventory", "state_dir"):
        value = data[key]
        if not isinstance(value, str) or not value or any(ord(c) < 32 for c in value):
            raise ValueError(f"{key} must be a nonempty path")
    cfg = {**DEFAULTS, **data}
    for key, (lo, hi) in LIMITS.items():
        v = cfg[key]
        if type(v) is not int or not lo <= v <= hi:
            raise ValueError(f"{key} must be an integer from {lo} to {hi}")
    inv = path.parent / Path(cfg["inventory"]).expanduser()
    state = path.parent / Path(cfg["state_dir"]).expanduser()
    hosts = [h for h in fleet.inventory(fleet.local_json(inv)) if cfg["group"] in h["groups"]]
    if not hosts:
        raise ValueError("group matches no registered hosts")
    policy = {k: cfg[k] for k in ("group", "disk_warn", "memory_warn", "confirm_runs", "max_gap_minutes")}
    scope = sorted((h["id"], h["ssh_alias"]) for h in hosts)
    fingerprint = hashlib.sha256(json.dumps([policy, scope], sort_keys=True).encode("ascii")).hexdigest()
    return cfg, hosts, state, fingerprint


def secure_handle(path, flags):
    fd = os.open(path, flags | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600)
    info = os.fstat(fd)
    if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) != 0o600 or info.st_nlink != 1:
        os.close(fd)
        raise ValueError("state and lock must be private regular files owned by the controller user")
    return fd


def read_state(path, fingerprint):
    fresh = {"schema_version": 1, "policy": fingerprint, "last_epoch": 0, "hosts": {}, "events": []}
    try:
        handle = secure_handle(path, os.O_RDONLY)
    except FileNotFoundError:
        return fresh
    with os.fdopen(handle, "rb") as source:
        raw = source.read(STATE_LIMIT + 1)
    if len(raw) > STATE_LIMIT:
        raise ValueError("state exceeds 256 KiB; preserved")
    data = json.loads(raw.decode("utf-8"))
    if (not isinstance(data, dict) or type(data.get("schema_version")) is not int or data["schema_version"] != 1
            or type(data.get("last_epoch")) is not int or data["last_epoch"] < 0
            or not isinstance(data.get("hosts"), dict) or not isinstance(data.get("events"), list)
            or len(data["hosts"]) > 64 or len(data["events"]) > HISTORY_LIMIT):
        raise ValueError("invalid local state; preserved")
    if data.get("policy") != fingerprint:
        raise ValueError("targets or policy changed; choose a new private state directory to start a new baseline")
    for host, v in data["hosts"].items():
        if (not fleet.valid_token(host) or not isinstance(v, dict) or v.get("stable") not in (None, *fleet.STATES)
                or v.get("pending") not in (None, *fleet.STATES)
                or type(v.get("count")) is not int or not 0 <= v["count"] <= 5):
            raise ValueError("invalid host state; preserved")
    return data


def save_state(directory, state):
    tmp = None
    try:
        with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", prefix=".fleet-", dir=directory, delete=False) as out:
            tmp = out.name
            json.dump(state, out, ensure_ascii=True, allow_nan=False, separators=(",", ":"))
            out.write("\n")
            out.flush()
            os.fsync(out.fileno())
        os.replace(tmp, directory / FILENAME)
        tmp = None
    finally:
        if tmp is not None:
            os.unlink(tmp)


def transition(old, current, confirms, expired=False):
    stable = old.get("stable")
    pending = None if expired else old.get("pending")
    count = 0 if expired else old.get("count", 0)
    if current == stable or (current == "ok" and stable is None):
        return {"stable": current, "pending": None, "count": 0}, None
    count = count + 1 if pending == current else 1
    if count < confirms:
        return {"stable": stable, "pending": current, "count": count}, None
    event = fleet.change(current, stable)
    return {"stable": current, "pending": None, "count": 0}, event


def execute(cfg, hosts, directory, fingerprint):
    # fcntl is deliberately imported only for an explicit run on a POSIX controller.
    import fcntl

    ssh = shutil.which("ssh")
    if ssh is None:
        raise ValueError("OpenSSH client not found")
    info = directory.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) != 0o700:
        raise ValueError("state_dir must be an existing non-symlink directory owned by you with mode 0700")
    with os.fdopen(secure_handle(directory / "fleet.lock", os.O_CREAT | os.O_RDWR), "rb+") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return  # Another run already owns this state directory.
        saved = read_state(directory / FILENAME, fingerprint)
        with concurrent.futures.ThreadPoolExecutor(max_workers=cfg["jobs"]) as pool:
            rows = list(pool.map(lambda host: fleet.observation(
                ssh, host, cfg["timeout"], cfg["disk_warn"], cfg["memory_warn"]), hosts))
        now = int(time.time())
        stamp = datetime.datetime.fromtimestamp(now, datetime.timezone.utc).isoformat()
        gap = now - saved["last_epoch"]
        expired = not 0 <= gap <= 60 * cfg["max_gap_minutes"]
        updates, events = {}, []
        for row in rows:
            host = row["id"]
            updates[host], event = transition(
                saved["hosts"].get(host, {}), row["status"], cfg["confirm_runs"], expired)
            if event is not None:
                events.append({
                    "schema_version": 1, "time": stamp, "id": host, "group": cfg["group"],
                    "event": event, "status": row["status"], "reason": row["reason"],
                    "memory_used_percent": row["memory_used_percent"],
                    "system_disk_used_percent": row["system_disk_used_percent"],
                })
        new = {**saved, "last_epoch": now, "hosts": updates,
               "events": (saved["events"] + events)[-HISTORY_LIMIT:]}
        save_state(directory, new)
        for event in events:
            print(json.dumps(event, ensure_ascii=True, allow_nan=False), flush=True)


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--config", type=Path, required=True)
    cli.add_argument("--run", action="store_true", help="explicitly opt in to read-only SSH and local state writes")
    args = cli.parse_args()
    try:
        cfg, hosts, directory, fingerprint = setup(args.config)
        if not args.run:
            print(json.dumps({"schema_version": 1, "mode": "offline_preview", "group": cfg["group"],
                              "hosts": [h["id"] for h in hosts], "confirm_runs": cfg["confirm_runs"],
                              "jobs": cfg["jobs"], "timeout": cfg["timeout"]}, ensure_ascii=True))
            return 0
        if os.name != "posix":
            raise ValueError("runs require a POSIX controller (use WSL on Windows)")
        execute(cfg, hosts, directory, fingerprint)
        return 0
    except (OSError, ValueError, RecursionError) as exc:
        print(f"Fleet schedule: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
