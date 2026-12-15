"""Compare two local ShellBento snapshots without probing the live system."""

import argparse
import json
import math
import os
import stat
import sys

MAX_BYTES = 1024 * 1024
METRICS = (
    ("1m load", ("load", "1m"), ""),
    ("Memory available", ("memory_kb", "available"), " MiB", 1024),
    ("Memory used", ("memory_kb", "used_percent"), "%", 1, " pp"),
    ("System disk available", ("system_disk_kb", "available"), " MiB", 1024),
    ("System disk used", ("system_disk_kb", "used_percent"), "%", 1, " pp"),
    ("Startup entries", ("startup_entries",), ""),
    ("Listening TCP ports", ("listening_tcp_ports",), ""),
    ("Failed systemd services", ("failed_services",), ""),
    ("Collection warnings", ("warning_count",), ""),
)


def read_snapshot(path):
    # Refuse pipes/devices and cap memory. utf-8-sig accepts Windows PowerShell's BOM.
    if not stat.S_ISREG(os.stat(path).st_mode):
        raise ValueError("snapshot must be a regular file")
    with open(path, "rb") as handle:
        data = handle.read(MAX_BYTES + 1)
    if len(data) > MAX_BYTES:
        raise ValueError("snapshot exceeds 1 MiB")
    obj = json.loads(data.decode("utf-8-sig"))
    if not isinstance(obj, dict) or type(obj.get("schema_version", 1)) is not int or obj.get("schema_version", 1) != 1:
        raise ValueError("not a supported ShellBento snapshot")
    if not any(isinstance(obj.get(key), dict) for key in ("load", "memory_kb", "system_disk_kb")):
        raise ValueError("snapshot has no recognizable health fields")
    if isinstance(obj.get("warnings"), list):
        obj["warning_count"] = len(obj["warnings"])
    return obj


def metric(obj, path):
    for key in path:
        obj = obj.get(key) if isinstance(obj, dict) else None
    if type(obj) in (int, float) and 0 <= obj <= 10**16 and math.isfinite(obj):
        return obj
    return None


def compare(before, after):
    if before.get("platform") and after.get("platform") and before["platform"] != after["platform"]:
        raise ValueError("snapshots are from different platforms; use the same device")
    lines = ["ShellBento | Health snapshot comparison", "Metric | Before -> After | Difference"]
    changed_capacity = []
    for label, key in (("memory", "memory_kb"), ("system disk", "system_disk_kb")):
        a, b = (metric(obj, (key, "total")) for obj in (before, after))
        if a is not None and b is not None and a != b:
            changed_capacity.append(label)
    for label, key, unit, *extra in METRICS:
        scale = extra[0] if extra else 1
        delta_unit = extra[1] if len(extra) > 1 else unit
        a, b = (metric(obj, key) for obj in (before, after))
        if a is None and b is None:
            continue
        aa = "n/a" if a is None else f"{a / scale:.2f}".rstrip("0").rstrip(".") + unit
        bb = "n/a" if b is None else f"{b / scale:.2f}".rstrip("0").rstrip(".") + unit
        delta = "n/a" if a is None or b is None else f"{(b - a) / scale:+.2f}".rstrip("0").rstrip(".") + delta_unit
        lines.append(f"{label} | {aa} -> {bb} | {delta}")
    if len(lines) == 2:
        raise ValueError("neither snapshot has usable metrics")
    if changed_capacity:
        lines.append("Capacity changed: " + ", ".join(changed_capacity) + ". Check that both snapshots are comparable.")
    lines.append("Use the same device and workload. Deltas are not a performance benchmark; missing values are not zero.")
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("before")
    parser.add_argument("after")
    args = parser.parse_args()
    try:
        print(compare(read_snapshot(args.before), read_snapshot(args.after)))
    except (OSError, ValueError, RecursionError) as exc:
        print(f"Snapshot comparison failed: {exc}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
