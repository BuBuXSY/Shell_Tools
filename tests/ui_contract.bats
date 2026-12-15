#!/usr/bin/env bats

setup() {
    REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd -P)"
}

@test "UI helper keeps sourcing side-effect free and honors color controls" {
    run bash -c 'source "$1/lib/shell_tools_ui.sh"; [[ -z "${ST_UI_COLOR+x}" ]]' _ "$REPO_ROOT"
    [ "$status" -eq 0 ]

    run bash -c 'source "$1/lib/shell_tools_ui.sh"; st_ui_init never; st_ok ready' _ "$REPO_ROOT"
    [ "$status" -eq 0 ]
    [[ "$output" == *"[OK] ready"* ]]
    [[ "$output" != *$'\033['* ]]

    run env NO_COLOR=1 bash -c 'source "$1/lib/shell_tools_ui.sh"; st_ui_init always; st_ok ready' _ "$REPO_ROOT"
    [ "$status" -eq 0 ]
    [[ "$output" == *$'\033['* ]]

    run env TERM=dumb bash -c 'source "$1/lib/shell_tools_ui.sh"; st_ui_init always; st_ok ready' _ "$REPO_ROOT"
    [ "$status" -eq 0 ]
    [[ "$output" == *$'\033['* ]]

    run env NO_COLOR=1 TERM=dumb bash -c 'source "$1/lib/shell_tools_ui.sh"; st_ui_init never; st_ok ready' _ "$REPO_ROOT"
    [ "$status" -eq 0 ]
    [[ "$output" != *$'\033['* ]]

    run bash -c 'source "$1/lib/shell_tools_ui.sh"; st_ui_init always; st_ok ready' _ "$REPO_ROOT"
    [ "$status" -eq 0 ]
    [[ "$output" == *$'\033['* ]]
}

@test "health snapshot JSON remains parseable and stdout-only" {
    run "$REPO_ROOT/system_health_snapshot.sh" --format json
    [ "$status" -eq 0 ]
    [[ "$output" != *$'\033['* ]]
    node -e 'JSON.parse(process.argv[1])' "$output"
}

@test "health snapshot strict mode reports unavailable proc inputs" {
    run env ST_HEALTH_PROC_ROOT="$BATS_TEST_TMPDIR/missing-proc" "$REPO_ROOT/system_health_snapshot.sh" --format json --strict
    [ "$status" -eq 1 ]
    node -e 'const v=JSON.parse(process.argv[1]); if (!v.warnings.length) process.exit(1)' "$output"
}

@test "health snapshot validates arguments without collecting data" {
    run "$REPO_ROOT/system_health_snapshot.sh" --format xml
    [ "$status" -eq 2 ]
    [[ "$output" == *"无效输出格式"* ]]
}

@test "snapshot comparison reports real deltas and keeps unavailable metrics distinct" {
    command -v python3 >/dev/null || skip 'Python 3 required for snapshot comparison'
    old="$BATS_TEST_TMPDIR/old.json"
    new="$BATS_TEST_TMPDIR/new.json"
    printf '%s\n' '{"load":{"1m":1},"memory_kb":{"total":8192,"available":4096,"used_percent":50},"listening_tcp_ports":2,"failed_services":null,"warnings":[]}' > "$old"
    printf '%s\n' '{"schema_version":1,"platform":"linux","memory_kb":{"total":8192,"available":5120,"used_percent":37},"listening_tcp_ports":null,"failed_services":1,"warnings":[]}' > "$new"
    run "$REPO_ROOT/system_health_snapshot.sh" --compare "$old" "$new"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Memory available | 4 MiB -> 5 MiB | +1 MiB"* ]]
    [[ "$output" == *"Memory used | 50% -> 37% | -13 pp"* ]]
    [[ "$output" == *"Listening TCP ports | 2 -> n/a | n/a"* ]]
    [[ "$output" == *"Failed systemd services | n/a -> 1 | n/a"* ]]
}

@test "snapshot comparison rejects incompatible platforms and malformed file input" {
    command -v python3 >/dev/null || skip 'Python 3 required for snapshot comparison'
    old="$BATS_TEST_TMPDIR/old.json"
    new="$BATS_TEST_TMPDIR/new.json"
    printf '%s\n' '{"platform":"linux","memory_kb":{"available":4096}}' > "$old"
    printf '\357\273\277%s\n' '{"platform":"windows","memory_kb":{"available":4096}}' > "$new"
    run "$REPO_ROOT/system_health_snapshot.sh" --compare "$old" "$new"
    [ "$status" -eq 2 ]
    [[ "$output" == *"different platforms"* ]]
    printf 'not JSON\n' > "$new"
    run "$REPO_ROOT/system_health_snapshot.sh" --compare "$old" "$new"
    [ "$status" -eq 2 ]
    [[ "$output" == *"Snapshot comparison failed"* ]]
}

@test "snapshot comparison via same entry works with two real local captures" {
    command -v python3 >/dev/null || skip 'Python 3 required for snapshot comparison'
    old="$BATS_TEST_TMPDIR/old.json"
    new="$BATS_TEST_TMPDIR/new.json"
    "$REPO_ROOT/system_health_snapshot.sh" --format json > "$old"
    "$REPO_ROOT/system_health_snapshot.sh" --format json > "$new"
    run "$REPO_ROOT/shell_tools.sh" --run system_health_snapshot.sh -- --compare "$old" "$new"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Health snapshot comparison"* ]]
    [[ "$output" == *"System disk"* ]]
}
