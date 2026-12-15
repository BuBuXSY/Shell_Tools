#!/usr/bin/env bats

setup() {
    command -v python3 >/dev/null || skip 'Python 3 required'
    ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd -P)"
    REPORT="$BATS_TEST_TMPDIR/report.json"
    OUT="$BATS_TEST_TMPDIR/shellbento.prom"
    printf '%s\n' '{"schema_version":1,"captured_at":"2026-01-01T00:00:00Z","platform":"windows","memory_kb":{"used_percent":42.5},"system_disk_kb":{"used_percent":101},"warnings":["never export this"],"listening_tcp_ports":7}' > "$REPORT"
}

@test "Prometheus snapshot exports ratios and capture time but omits unavailable and private fields" {
    run python3 "$ROOT/lib/prometheus_export.py" "$REPORT" --host-id desk-1
    [ "$status" -eq 0 ]
    [[ "$output" == *'shellbento_snapshot_timestamp_seconds{host_id="desk-1"} 1767225600'* ]]
    [[ "$output" == *'shellbento_memory_used_ratio{host_id="desk-1"} 0.425'* ]]
    [[ "$output" == *'shellbento_system_disk_used_ratio{host_id="desk-1"} 1.01'* ]]
    [[ "$output" == *'shellbento_collection_warnings{host_id="desk-1"} 1'* ]]
    [[ "$output" != *'never export this'* && "$output" != *'listening_tcp_ports'* && "$output" != *'load_1m'* ]]
}

@test "Prometheus fleet preserves failed and unavailable states without inventing zero measurements" {
    printf '%s\n' '{"schema_version":1,"mode":"collect","captured_at":"2026-01-01T08:00:00+08:00","hosts":[{"id":"edge","status":"unavailable","groups":["private-group"],"load_1m":0,"memory_used_percent":null},{"id":"app","status":"failed","load_1m":3,"reason":"secret-error"}]}' > "$REPORT"
    run python3 "$ROOT/lib/prometheus_export.py" "$REPORT"
    [ "$status" -eq 0 ]
    [[ "$output" == *'shellbento_fleet_report_timestamp_seconds 1767225600'* ]]
    [[ "$output" == *'shellbento_fleet_host_status{host_id="app",status="failed"} 1'* ]]
    [[ "$output" == *'shellbento_fleet_host_status{host_id="edge",status="unavailable"} 1'* ]]
    [[ "$output" == *'shellbento_load_1m{host_id="edge"} 0'* ]]
    [[ "$output" != *'shellbento_load_1m{host_id="app"}'* && "$output" != *'memory_used_ratio'* ]]
    [[ "$output" != *'private-group'* && "$output" != *'secret-error'* ]]
}

@test "Prometheus textfile replaces atomically and retains last good file after bad data" {
    printf 'old\n' > "$OUT"
    ln "$OUT" "$BATS_TEST_TMPDIR/old-inode"
    run python3 "$ROOT/lib/prometheus_export.py" "$REPORT" --host-id desk --output "$OUT"
    [ "$status" -eq 0 ] && [ -z "$output" ]
    [ "$(cat "$BATS_TEST_TMPDIR/old-inode")" = old ]
    grep -q '^shellbento_memory_used_ratio' "$OUT"
    cp "$OUT" "$BATS_TEST_TMPDIR/good"
    printf '%s\n' '{"schema_version":1,"mode":"plan","captured_at":"2026-01-01T00:00:00Z"}' > "$REPORT"
    run python3 "$ROOT/lib/prometheus_export.py" "$REPORT" --output "$OUT"
    [ "$status" -eq 2 ]
    cmp "$OUT" "$BATS_TEST_TMPDIR/good"
    [ -z "$(find "$BATS_TEST_TMPDIR" -name '.shellbento-*' -print)" ]
}

@test "Prometheus rejects duplicate IDs, unsafe labels, symlinks and overwriting its own input" {
    ln -s "$REPORT" "$OUT"
    run python3 "$ROOT/lib/prometheus_export.py" "$REPORT" --host-id desk --output "$OUT"
    [ "$status" -eq 2 ] && [ -L "$OUT" ]
    rm "$OUT"
    ln "$REPORT" "$OUT"
    run python3 "$ROOT/lib/prometheus_export.py" "$REPORT" --host-id desk --output "$OUT"
    [ "$status" -eq 2 ]
    run python3 "$ROOT/lib/prometheus_export.py" "$REPORT" --host-id 'bad"id'
    [ "$status" -eq 2 ]
    printf '%s\n' '{"schema_version":1,"mode":"collect","captured_at":"2026-01-01T00:00:00Z","hosts":[{"id":"desk","status":"ok"},{"id":"desk","status":"ok"}]}' > "$REPORT"
    run python3 "$ROOT/lib/prometheus_export.py" "$REPORT"
    [ "$status" -eq 2 ]
}

@test "Prometheus stdin accepts BOM but rejects oversized or non-finite input" {
    { printf '\357\273\277'; cat "$REPORT"; } > "$REPORT.bom"
    run bash -c 'python3 "$1" - --host-id desk < "$2"' _ "$ROOT/lib/prometheus_export.py" "$REPORT.bom"
    [ "$status" -eq 0 ]
    python3 -c 'print("x" * (1024 * 1024))' > "$REPORT"
    run bash -c 'python3 "$1" - --host-id desk < "$2"' _ "$ROOT/lib/prometheus_export.py" "$REPORT"
    [ "$status" -eq 2 ]
    [[ "$output" == *'input exceeds 1 MiB'* ]]
    printf '%s\n' '{"schema_version":1,"captured_at":"2026-01-01T00:00:00Z","platform":"linux","load":{"1m":NaN}}' > "$REPORT"
    run python3 "$ROOT/lib/prometheus_export.py" "$REPORT" --host-id desk
    [ "$status" -eq 2 ]
}
