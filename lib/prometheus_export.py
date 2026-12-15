"""Convert ShellBento v1 snapshot or fleet JSON to Prometheus textfile gauges."""

import argparse
from datetime import datetime
import json
import math
import os
from pathlib import Path
import re
import stat
import sys
import tempfile

INPUT_LIMIT = 1024 * 1024
HOST_ID = re.compile(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,63}")
PLATFORMS = {"linux", "macos", "openwrt", "wsl", "windows"}
STATES = ("ok", "warning", "unavailable", "failed")
HELP = {
    "snapshot_timestamp_seconds": "Unix timestamp reported by the snapshot producer.",
    "fleet_report_timestamp_seconds": "Unix timestamp reported by the fleet collector.",
    "fleet_host_status": "One-hot status of the last fleet collection for this host.",
    "load_1m": "One-minute system load average.",
    "memory_used_ratio": "Reported proportion of memory in use.",
    "system_disk_used_ratio": "Reported system disk usage ratio; may exceed one.",
    "uptime_seconds": "Host uptime in seconds.",
    "collection_warnings": "Number of warnings in the health snapshot.",
}


def invalid_json(_value):
    raise ValueError("non-finite JSON number")


def numeric(value, limit):
    if value is None:
        return None
    if type(value) not in (int, float) or not 0 <= value <= limit:
        raise ValueError("metric value is outside its numeric range")
    return value


def selected(obj, key, field):
    entry = obj.get(key)
    if entry is None:
        return None
    if not isinstance(entry, dict):
        raise ValueError("invalid metric section")
    return entry.get(field)


def epoch(obj):
    value = obj.get("captured_at")
    if not isinstance(value, str):
        raise ValueError("a timezone-aware captured_at is required")
    value = value[:-1] + "+00:00" if value.endswith("Z") else value
    stamp = datetime.fromisoformat(value)
    if stamp.utcoffset() is None:
        raise ValueError("a timezone-aware captured_at is required")
    return stamp.timestamp()


def render(obj, host):
    if not isinstance(obj, dict) or type(obj.get("schema_version")) is not int or obj["schema_version"] != 1:
        raise ValueError("expected ShellBento schema_version 1")
    series = {key: [] for key in HELP}

    def emit(key, value, labels=""):
        if value is not None and math.isfinite(value):
            series[key].append(f"{labels} {value:.15g}")

    def resources(label, load, memory, disk, warnings):
        emit("load_1m", numeric(load, 1e6), label)
        for key, value, limit in (("memory_used_ratio", memory, 100), ("system_disk_used_ratio", disk, 10000)):
            value = numeric(value, limit)
            emit(key, None if value is None else value / 100, label)
        emit("collection_warnings", numeric(warnings, 1e6), label)

    captured = epoch(obj)
    if "mode" in obj or "hosts" in obj:
        if host is not None or obj.get("mode") != "collect":
            raise ValueError("fleet export requires collected JSON and does not accept --host-id")
        hosts = obj.get("hosts")
        if not isinstance(hosts, list) or not 1 <= len(hosts) <= 64:
            raise ValueError("expected 1 to 64 collected hosts")
        seen = set()
        emit("fleet_report_timestamp_seconds", captured)
        for row in hosts:
            if not isinstance(row, dict):
                raise ValueError("invalid fleet host row")
            ident, state = row.get("id"), row.get("status")
            if not isinstance(ident, str) or not HOST_ID.fullmatch(ident) or ident in seen or state not in STATES:
                raise ValueError("invalid or duplicate fleet host ID or status")
            seen.add(ident)
            for candidate in STATES:
                emit("fleet_host_status", int(candidate == state), '{host_id="%s",status="%s"}' % (ident, candidate))
            if state != "failed":
                resources('{host_id="%s"}' % ident, row.get("load_1m"), row.get("memory_used_percent"),
                          row.get("system_disk_used_percent"), row.get("collection_warnings"))
    else:
        if host is None or not HOST_ID.fullmatch(host):
            raise ValueError("a local snapshot requires a valid --host-id")
        if not isinstance(obj.get("platform"), str) or obj["platform"] not in PLATFORMS:
            raise ValueError("unrecognized snapshot platform")
        label = '{host_id="%s"}' % host
        warnings = obj.get("warnings")
        if warnings is not None and not isinstance(warnings, list):
            raise ValueError("invalid snapshot warnings")
        emit("snapshot_timestamp_seconds", captured, label)
        emit("uptime_seconds", numeric(obj.get("uptime_seconds"), 1e12), label)
        resources(label, selected(obj, "load", "1m"), selected(obj, "memory_kb", "used_percent"),
                  selected(obj, "system_disk_kb", "used_percent"), None if warnings is None else len(warnings))

    lines = []
    for key, samples in series.items():
        if samples:
            name = f"shellbento_{key}"
            lines.extend((f"# HELP {name} {HELP[key]}", f"# TYPE {name} gauge"))
            lines.extend(name + sample for sample in sorted(samples))
    return "\n".join(lines) + "\n"


def read_report(source):
    if source == "-":
        raw = sys.stdin.buffer.read(INPUT_LIMIT + 1)
    else:
        if not stat.S_ISREG(os.stat(source).st_mode):
            raise ValueError("input must be a regular file or stdin")
        with open(source, "rb") as stream:
            raw = stream.read(INPUT_LIMIT + 1)
    if len(raw) > INPUT_LIMIT:
        raise ValueError("input exceeds 1 MiB")
    return json.loads(raw.decode("utf-8-sig"), parse_constant=invalid_json)


def publish(path, payload, source):
    if path.suffix != ".prom" or path.is_symlink():
        raise ValueError("output must be a .prom file, not a symlink")
    if path.exists():
        if not path.is_file() or (source != "-" and os.path.samefile(path, source)):
            raise ValueError("output must be a regular file different from input")
    fd, temporary = tempfile.mkstemp(prefix=".shellbento-", suffix=".tmp", dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as stream:
            stream.write(payload.encode("utf-8"))
            stream.flush()
            os.fsync(stream.fileno())
        os.chmod(temporary, 0o644)
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("report", help="v1 JSON report path, or - for stdin")
    cli.add_argument("--host-id", help="stable operator-chosen ID, required for a local snapshot")
    cli.add_argument("--output", type=Path, help="atomically replace this .prom file; default stdout")
    args = cli.parse_args()
    try:
        output = render(read_report(args.report), args.host_id)
        if args.output is None:
            sys.stdout.write(output)
            sys.stdout.flush()
        else:
            publish(args.output, output, args.report)
    except json.JSONDecodeError:
        cli.error("invalid JSON report")
    except (OSError, ValueError, OverflowError, RecursionError) as exc:
        cli.error(str(exc))
    return 0


if __name__ == "__main__":
    sys.exit(main())
