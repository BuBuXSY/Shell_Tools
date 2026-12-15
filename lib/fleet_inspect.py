"""Read a ShellBento host inventory and optionally collect fixed SSH health snapshots."""

import argparse
import concurrent.futures
import csv
import datetime
import json
import math
import os
import re
import selectors
import shutil
import stat
import subprocess
import sys
import time

TOKEN = re.compile(r"[a-zA-Z0-9][a-zA-Z0-9_.-]{0,63}\Z")
LIMIT = 65536
REMOTE = 'exec "$HOME/.local/share/ShellBento/system_health_snapshot.sh" --format json'
SSH_OPTIONS = (
    "BatchMode=yes", "StrictHostKeyChecking=yes", "UpdateHostKeys=no",
    "ClearAllForwardings=yes", "ForwardAgent=no", "ForwardX11=no",
    "PermitLocalCommand=no", "ControlMaster=no", "ControlPath=none",
    "RequestTTY=no", "ConnectionAttempts=1", "ConnectTimeout=5",
)
VALUES = ("load_1m", "memory_used_percent", "system_disk_used_percent", "collection_warnings")
STATES = ("ok", "warning", "unavailable", "failed")


def local_json(path):
    if not stat.S_ISREG(os.stat(path).st_mode):
        raise ValueError("expected a regular JSON file")
    with open(path, "rb") as source:
        raw = source.read(LIMIT + 1)
    if len(raw) > LIMIT:
        raise ValueError("local JSON exceeds 64 KiB")
    return json.loads(raw.decode("utf-8-sig"))


def valid_token(value):
    return isinstance(value, str) and TOKEN.fullmatch(value) is not None


def inventory(data):
    if not isinstance(data, dict) or set(data) != {"schema_version", "hosts"} or type(data["schema_version"]) is not int or data["schema_version"] != 1:
        raise ValueError("inventory must use schema_version 1 and hosts")
    rows = data["hosts"]
    if not isinstance(rows, list) or not 1 <= len(rows) <= 64:
        raise ValueError("inventory must contain 1–64 hosts")
    ids, aliases = set(), set()
    for row in rows:
        if not isinstance(row, dict) or set(row) != {"id", "ssh_alias", "groups"}:
            raise ValueError("each host must have only id, ssh_alias, and groups")
        host, alias, groups = (row[k] for k in ("id", "ssh_alias", "groups"))
        if not valid_token(host) or not valid_token(alias) or host.casefold() in ids or alias.casefold() in aliases:
            raise ValueError("host IDs and SSH aliases must be simple names and unique")
        if not isinstance(groups, list) or not 1 <= len(groups) <= 8 or not all(valid_token(g) for g in groups) or len(set(groups)) != len(groups):
            raise ValueError("each host must have 1–8 distinct group names")
        ids.add(host.casefold())
        aliases.add(alias.casefold())
    return rows


def snapshot_metric(obj, path, limit):
    for key in path:
        obj = obj.get(key) if isinstance(obj, dict) else None
    if type(obj) in (int, float) and 0 <= obj <= limit and math.isfinite(obj):
        return obj
    return None


def collect_output(ssh, alias, timeout):
    # The SSH destination is the only inventory value in the process arguments.
    args = [ssh, "-nT", *[part for option in SSH_OPTIONS for part in ("-o", option)], "--", alias, REMOTE]
    deadline = time.monotonic() + timeout
    with subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL) as proc:
        result = bytearray()
        try:
            with selectors.DefaultSelector() as sel:
                sel.register(proc.stdout, selectors.EVENT_READ)
                while True:
                    remaining = deadline - time.monotonic()
                    if remaining <= 0 or not sel.select(remaining):
                        raise TimeoutError
                    chunk = os.read(proc.stdout.fileno(), 8192)
                    if not chunk:
                        break
                    result.extend(chunk)
                    if len(result) > LIMIT:
                        raise ValueError("response_too_large")
            remaining = deadline - time.monotonic()
            if proc.wait(timeout=max(0, remaining)) != 0:
                raise RuntimeError("ssh_or_remote_snapshot_failed")
            return bytes(result)
        finally:
            if proc.poll() is None:
                proc.kill()


def observation(ssh, host, timeout, disk_threshold, memory_threshold):
    row = {"id": host["id"], "groups": host["groups"], "status": "failed", "reason": None, "platform": None}
    row.update(dict.fromkeys(VALUES))
    try:
        raw = collect_output(ssh, host["ssh_alias"], timeout)
    except (TimeoutError, subprocess.TimeoutExpired):
        return dict(row, reason="timeout")
    except (ValueError, RuntimeError) as exc:
        return dict(row, reason=str(exc))
    except OSError:
        return dict(row, reason="ssh_start_failed")
    try:
        snap = json.loads(raw.decode("utf-8-sig"))
        if not isinstance(snap, dict) or type(snap.get("schema_version")) is not int or snap["schema_version"] != 1:
            raise ValueError
        if snap.get("platform") not in ("linux", "openwrt", "macos", "wsl"):
            raise ValueError
    except (ValueError, RecursionError):
        return dict(row, reason="invalid_snapshot")
    row["platform"] = snap["platform"]
    row["load_1m"] = snapshot_metric(snap, ("load", "1m"), 1000000)
    row["memory_used_percent"] = mem = snapshot_metric(snap, ("memory_kb", "used_percent"), 100)
    row["system_disk_used_percent"] = disk = snapshot_metric(snap, ("system_disk_kb", "used_percent"), 10000)
    if isinstance(snap.get("warnings"), list):
        row["collection_warnings"] = len(snap["warnings"])
    if (mem is not None and mem >= memory_threshold) or (disk is not None and disk >= disk_threshold):
        row.update(status="warning", reason="threshold_reached")
    elif mem is None or disk is None:
        row.update(status="unavailable", reason="missing_memory_or_disk")
    else:
        row.update(status="ok")
    return row


def baseline_status(report, config):
    if (not isinstance(report, dict) or type(report.get("schema_version")) is not int
            or report["schema_version"] != 1 or report.get("mode") != "collect"
            or report.get("thresholds") != config or not isinstance(report.get("hosts"), list)):
        raise ValueError("baseline must be a v1 collection report with the same thresholds")
    known = {}
    for row in report["hosts"]:
        if not isinstance(row, dict) or not valid_token(row.get("id")) or row.get("status") not in STATES or row["id"] in known:
            raise ValueError("invalid or duplicate host in baseline")
        known[row["id"]] = row["status"]
    return known


def change(current, previous):
    if previous == current:
        return "steady" if current == "ok" else "repeat"
    if current == "ok":
        return "recovered" if previous is not None else "first_ok"
    if previous in (None, "ok"):
        return "new_issue"
    return "changed_issue"


def display(report, fmt):
    rows = report["hosts"]
    if fmt == "json":
        print(json.dumps(report, ensure_ascii=True, allow_nan=False))
    elif fmt == "csv":
        fields = ("id", "groups", "status", "reason", "platform", *VALUES, "change")
        writer = csv.DictWriter(sys.stdout, fieldnames=fields)
        writer.writeheader()
        for row in rows:
            writer.writerow(dict(row, groups=";".join(row["groups"])))
    else:
        print("ShellBento fleet | " + report["mode"])
        for row in rows:
            suffix = f" ({row['reason']})" if row.get("reason") else ""
            if row.get("change"):
                suffix += f" [{row['change']}]"
            detail = ""
            if report["mode"] == "collect":
                mem, disk = row.get("memory_used_percent"), row.get("system_disk_used_percent")
                memory = "n/a" if mem is None else f"{mem:g}%"
                storage = "n/a" if disk is None else f"{disk:g}%"
                detail = f" | RAM {memory}, disk {storage}"
            print(f"{row['id']} | {','.join(row['groups'])} | {row['status']}{suffix}{detail}")
        print("Summary: " + ", ".join(f"{k}={v}" for k, v in report["summary"].items()))


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--inventory", required=True)
    cli.add_argument("--collect", action="store_true", help="opt in to read-only SSH; default is offline plan")
    scope = cli.add_mutually_exclusive_group()
    scope.add_argument("--group")
    scope.add_argument("--target")
    scope.add_argument("--all", action="store_true")
    cli.add_argument("--format", choices=("text", "json", "csv"), default="text")
    cli.add_argument("--jobs", type=int, choices=range(1, 9), default=3, metavar="1-8")
    cli.add_argument("--timeout", type=int, choices=range(3, 61), default=12, metavar="3-60")
    cli.add_argument("--disk-warn", type=int, choices=range(1, 101), default=90, metavar="1-100")
    cli.add_argument("--memory-warn", type=int, choices=range(1, 101), default=90, metavar="1-100")
    cli.add_argument("--baseline", help="compare with a saved v1 JSON report; used only with --collect")
    args = cli.parse_args()
    if args.collect and not (args.group or args.target or args.all):
        cli.error("--collect requires --group, --target, or --all")
    if args.baseline and not args.collect:
        cli.error("--baseline requires --collect")
    thresholds = {"disk_percent": args.disk_warn, "memory_percent": args.memory_warn}
    try:
        hosts = inventory(local_json(args.inventory))
        if args.group:
            hosts = [h for h in hosts if args.group in h["groups"]]
        if args.target:
            hosts = [h for h in hosts if args.target == h["id"]]
        if not hosts:
            raise ValueError("selection matches no registered hosts")
        known = baseline_status(local_json(args.baseline), thresholds) if args.baseline else {}
    except (OSError, ValueError, RecursionError) as exc:
        cli.error(str(exc))
    if args.collect:
        ssh = shutil.which("ssh")
        if not ssh or os.name != "posix":
            cli.error("collection requires OpenSSH on a Linux/macOS/WSL controller")
        with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
            rows = list(pool.map(
                lambda h: observation(ssh, h, args.timeout, args.disk_warn, args.memory_warn),
                hosts,
            ))
        for row in rows:
            row["change"] = change(row["status"], known.get(row["id"]))
        states = STATES
    else:
        rows = [{"id": h["id"], "groups": h["groups"], "status": "planned"} for h in hosts]
        states = ("planned",)
    display({
        "schema_version": 1, "mode": "collect" if args.collect else "plan",
        "captured_at": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
        "thresholds": thresholds, "summary": {state: sum(r["status"] == state for r in rows) for state in states},
        "hosts": rows,
    }, args.format)
    return int(args.collect and any(r["status"] != "ok" for r in rows))


if __name__ == "__main__":
    sys.exit(main())
