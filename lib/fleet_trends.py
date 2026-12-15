"""Read saved ShellBento fleet reports and compare host observations offline."""

import argparse
import csv
from datetime import datetime, timezone
import json
import math
import os
import re
import stat
import sys

TOKEN = re.compile(r"[a-zA-Z0-9][a-zA-Z0-9_.-]{0,63}\Z")
TIMESTAMP = re.compile(r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?(?:Z|[+-]\d{2}:\d{2})\Z")
METRICS = {
    "load_1m": 1000000,
    "memory_used_percent": 100,
    "system_disk_used_percent": 10000,
    "collection_warnings": 65536,
}
STATES = ("ok", "warning", "unavailable", "failed")
THRESHOLDS = ("disk_percent", "memory_percent")
FILE_LIMIT = 65536
REPORT_LIMIT = 128


def token(value):
    return isinstance(value, str) and TOKEN.fullmatch(value) is not None


def timestamp(value):
    if not isinstance(value, str) or TIMESTAMP.fullmatch(value) is None:
        raise ValueError("capture time must be an ISO 8601 timestamp with an offset")
    fmt = "%Y-%m-%dT%H:%M:%S.%f%z" if "." in value else "%Y-%m-%dT%H:%M:%S%z"
    try:
        return datetime.strptime(value, fmt).astimezone(timezone.utc)
    except (ValueError, OverflowError):
        raise ValueError("invalid capture time") from None


def unique_keys(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("duplicate JSON key")
        result[key] = value
    return result


def reject_constant(_):
    raise ValueError("non-finite JSON number")


def read_report(path):
    # Restrict the inputs to explicitly named regular files; never wait on a pipe.
    if not stat.S_ISREG(os.lstat(path).st_mode):
        raise ValueError("expected a regular, non-symlink JSON file")
    flags = (os.O_RDONLY | getattr(os, "O_BINARY", 0)
             | getattr(os, "O_NONBLOCK", 0) | getattr(os, "O_NOFOLLOW", 0))
    with os.fdopen(os.open(path, flags), "rb") as source:
        info = os.fstat(source.fileno())
        if not stat.S_ISREG(info.st_mode) or info.st_size > FILE_LIMIT:
            raise ValueError("expected a regular JSON file no larger than 64 KiB")
        raw = source.read(FILE_LIMIT + 1)
    if len(raw) > FILE_LIMIT:
        raise ValueError("JSON exceeds 64 KiB")
    return json.loads(raw.decode("utf-8-sig"), object_pairs_hook=unique_keys, parse_constant=reject_constant)


def observations(report):
    if (not isinstance(report, dict) or type(report.get("schema_version")) is not int
            or report["schema_version"] != 1 or report.get("mode") != "collect"):
        raise ValueError("expected a v1 fleet collect report, not an offline plan or alert history")
    captured = timestamp(report.get("captured_at"))
    policy = report.get("thresholds")
    if (not isinstance(policy, dict) or set(policy) != set(THRESHOLDS)
            or any(type(policy[k]) is not int or not 1 <= policy[k] <= 100 for k in THRESHOLDS)):
        raise ValueError("invalid collection thresholds")
    hosts = report.get("hosts")
    if not isinstance(hosts, list) or not 1 <= len(hosts) <= 64:
        raise ValueError("report must contain 1–64 hosts")
    seen, rows = set(), []
    for row in hosts:
        if not isinstance(row, dict) or not token(row.get("id")):
            raise ValueError("invalid host ID")
        host = row["id"]
        if host.casefold() in seen:
            raise ValueError("duplicate host ID in report")
        seen.add(host.casefold())
        groups, status = row.get("groups"), row.get("status")
        if (not isinstance(groups, list) or not 1 <= len(groups) <= 8
                or not all(token(group) for group in groups) or len(set(groups)) != len(groups)):
            raise ValueError("invalid host groups")
        if status not in STATES:
            raise ValueError("invalid host status")
        metrics = {}
        for key, maximum in METRICS.items():
            value = row.get(key)
            if value is not None and (type(value) not in (float, int) or not 0 <= value <= maximum
                                      or not math.isfinite(value)
                                      or (key == "collection_warnings" and type(value) is not int)):
                raise ValueError(f"invalid {key} value")
            metrics[key] = value if status != "failed" else None
        rows.append((host, {
            "captured_at": captured.isoformat(),
            "groups": sorted(groups),
            "status": status,
            "thresholds": {key: policy[key] for key in THRESHOLDS},
            **metrics,
        }))
    return captured, rows


def summarize_series(series):
    result = {}
    for name in METRICS:
        samples = [(row["captured_at"], row[name]) for row in series if row[name] is not None]
        values = [value for _, value in samples]
        latest = series[-1][name]
        result[name] = {
            "samples": len(samples),
            "minimum": min(values) if values else None,
            "maximum": max(values) if values else None,
            "latest": latest,
            "delta": round(latest - values[0], 6) if latest is not None and len(values) > 1 else None,
            "first_sample_at": samples[0][0] if samples else None,
            "last_sample_at": samples[-1][0] if samples else None,
        }
    return result


def trends(paths, group, target):
    reports, identities, by_host = set(), {}, {}
    for index, path in enumerate(paths, 1):
        try:
            captured, rows = observations(read_report(path))
            reports.add(captured)
            for host, point in rows:
                if identities.setdefault(host.casefold(), host) != host:
                    raise ValueError("host ID spelling changes across reports")
                existing = by_host.setdefault(host, {}).setdefault(captured, point)
                if existing != point:
                    raise ValueError("conflicting observations for the same host and capture time")
        except (OSError, ValueError, RecursionError) as exc:
            # Report the position, not a raw path or arbitrary contents.
            detail = exc.strerror if isinstance(exc, OSError) else str(exc)
            raise ValueError(f"report #{index}: {detail or 'could not read input'}") from None

    if len(reports) < 2:
        raise ValueError("at least two distinct capture times are required")
    latest = max(reports)
    hosts = []
    for host in sorted(by_host, key=str.casefold):
        if target and host != target:
            continue
        data = [
            (captured, point) for captured, point in sorted(by_host[host].items())
            if not group or group in point["groups"]
        ]
        if not data:
            continue
        series = [point for _, point in data]
        hosts.append({
            "id": host,
            "latest_observed_at": series[-1]["captured_at"],
            "observed_in_latest_input": data[-1][0] == latest,
            "latest_status": series[-1]["status"],
            "observations": len(series),
            "metrics": summarize_series(series),
            "series": series,
        })
    if not hosts:
        raise ValueError("selection matched no host observations")
    policies = {
        tuple(point["thresholds"][key] for key in THRESHOLDS)
        for host in hosts for point in host["series"]
    }
    return {
        "schema_version": 1,
        "mode": "fleet_trends",
        "thresholds_vary": len(policies) > 1,
        "distinct_capture_times": len(reports),
        "from": min(reports).isoformat(),
        "through": latest.isoformat(),
        "hosts": hosts,
    }


def print_result(result, fmt):
    if fmt == "json":
        print(json.dumps(result, ensure_ascii=True, allow_nan=False))
    elif fmt == "csv":
        writer = csv.writer(sys.stdout, lineterminator="\n")
        writer.writerow(("captured_at", "id", "groups", "status", "disk_warn_percent", "memory_warn_percent", *METRICS))
        for host in result["hosts"]:
            for row in host["series"]:
                writer.writerow((
                    row["captured_at"], host["id"], ";".join(row["groups"]), row["status"],
                    *(row["thresholds"][key] for key in THRESHOLDS), *(row[key] for key in METRICS),
                ))
    else:
        print(f"ShellBento fleet trends | {result['from']} to {result['through']} ({result['distinct_capture_times']} capture times)")
        print("Values show latest observation and change from the first available sample; n/a means missing.")
        if result["thresholds_vary"]:
            print("Collection thresholds vary; status differences may reflect policy, not a host change.")
        for host in result["hosts"]:
            cells = []
            for label, key, unit in (
                ("RAM", "memory_used_percent", "%"), ("disk", "system_disk_used_percent", "%"),
                ("load 1m", "load_1m", ""),
            ):
                metric = host["metrics"][key]
                value, delta = metric["latest"], metric["delta"]
                reading = "n/a" if value is None else f"{value:g}{unit}"
                if delta is not None:
                    reading += f" ({delta:+g}{' pp' if unit else ''})"
                cells.append(f"{label} {reading}")
            freshness = "" if host["observed_in_latest_input"] else " | absent from latest input"
            print(f"{host['id']} | {host['latest_status']} @ {host['latest_observed_at']} "
                  f"| {host['observations']} recorded | {' | '.join(cells)}{freshness}")


def main():
    cli = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    cli.add_argument("--format", choices=("text", "json", "csv"), default="text")
    scope = cli.add_mutually_exclusive_group()
    scope.add_argument("--group", help="limit each report to this inventory group")
    scope.add_argument("--target", help="limit each report to this host ID")
    cli.add_argument("reports", metavar="REPORT.json", nargs="+", help="2–128 saved v1 fleet collect reports")
    args = cli.parse_args()
    if not 2 <= len(args.reports) <= REPORT_LIMIT:
        cli.error(f"provide 2–{REPORT_LIMIT} saved fleet collect reports")
    if any(value is not None and not token(value) for value in (args.group, args.target)):
        cli.error("invalid host ID or group")
    try:
        report = trends(args.reports, args.group, args.target)
    except ValueError as exc:
        cli.error(str(exc))
    print_result(report, args.format)
    return 0


if __name__ == "__main__":
    sys.exit(main())
