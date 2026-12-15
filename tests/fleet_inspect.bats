#!/usr/bin/env bats

setup() {
    command -v python3 >/dev/null || skip 'Python 3 required'
    ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd -P)"
    INV="$BATS_TEST_TMPDIR/hosts.json"
    mkdir -p "$BATS_TEST_TMPDIR/bin"
    export FLEET_TRACE="$BATS_TEST_TMPDIR/ssh.trace"
    export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
    cp "$ROOT/examples/hosts.example.json" "$INV"
    cat > "$BATS_TEST_TMPDIR/bin/ssh" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$FLEET_TRACE"
while [ "$1" != -- ]; do shift; done
shift
[ "$2" = 'exec "$HOME/.local/share/ShellBento/system_health_snapshot.sh" --format json' ] || exit 9
case "$1" in
    my-edge-a) printf '%s\n' '{"schema_version":1,"platform":"openwrt","load":{"1m":0.2},"memory_kb":{"used_percent":22},"system_disk_kb":{"used_percent":97},"warnings":["untrusted secret marker"]}' ;;
    my-app-a) exit 255 ;;
    invalid) printf 'not JSON\n' ;;
    huge) python3 -c 'print("x"*70000)' ;;
    slow) exec sleep 20 ;;
    good) printf '%s\n' '{"schema_version":1,"platform":"linux","memory_kb":{"used_percent":30},"system_disk_kb":{"used_percent":35},"warnings":[]}' ;;
    missing) printf '%s\n' '{"schema_version":1,"platform":"linux","memory_kb":{"used_percent":null},"system_disk_kb":{"used_percent":45},"warnings":["missing"]}' ;;
    *) exit 9 ;;
esac
SH
    chmod +x "$BATS_TEST_TMPDIR/bin/ssh"
}

@test "fleet plan is offline, validates inventory and requires explicit scope for SSH" {
    run "$ROOT/shell_tools.sh" --run remote_inspection.sh -- --inventory "$INV" --group edge --format json
    [ "$status" -eq 0 ]
    [[ "$output" == *'"planned": 1'* && "$output" != *'app-a'* ]]
    run "$ROOT/remote_inspection.sh" --inventory "$INV" --collect
    [ "$status" -eq 2 ]
    run "$ROOT/remote_inspection.sh" --inventory "$INV" --collect --group nonexistent
    [ "$status" -eq 2 ]
    printf '%s\n' '{"schema_version":1,"hosts":[{"id":"valid","ssh_alias":"--unsafe","groups":["lab"]}]}' > "$INV"
    run "$ROOT/remote_inspection.sh" --inventory "$INV" --collect --all
    [ "$status" -eq 2 ]
    [ ! -f "$FLEET_TRACE" ]
}

@test "fleet collects only selected known hosts and emits sanitized JSON and CSV" {
    run "$ROOT/remote_inspection.sh" --inventory "$INV" --collect --group edge --format json
    [ "$status" -eq 1 ]
    [[ "$output" == *'"status": "warning"'* && "$output" != *'app-a'* && "$output" != *'secret marker'* ]]
    grep -q 'StrictHostKeyChecking=yes' "$FLEET_TRACE"
    grep -q 'ForwardAgent=no' "$FLEET_TRACE"
    grep -q 'ControlPath=none' "$FLEET_TRACE"
    ! grep -q 'my-app-a' "$FLEET_TRACE"
    run "$ROOT/remote_inspection.sh" --inventory "$INV" --collect --all --format csv --jobs 2
    [ "$status" -eq 1 ]
    [[ "$output" == *'app-a,app;lab,failed,ssh_or_remote_snapshot_failed'* ]]
    [[ "$output" == *'edge-a,edge;lab,warning,threshold_reached,openwrt'* ]]
}

@test "fleet bounds timeout, oversize and malformed responses without fabricating health" {
    printf '%s\n' '{"schema_version":1,"hosts":[{"id":"a","ssh_alias":"slow","groups":["lab"]},{"id":"b","ssh_alias":"huge","groups":["lab"]},{"id":"c","ssh_alias":"invalid","groups":["lab"]},{"id":"d","ssh_alias":"missing","groups":["lab"]}]}' > "$INV"
    run "$ROOT/remote_inspection.sh" --inventory "$INV" --collect --all --jobs 4 --timeout 3 --format json
    [ "$status" -eq 1 ]
    python3 -c 'import json,sys; h=json.loads(sys.argv[1])["hosts"]; assert [(i["status"],i["reason"]) for i in h]==[("failed","timeout"),("failed","response_too_large"),("failed","invalid_snapshot"),("unavailable","missing_memory_or_disk")] and h[3]["memory_used_percent"] is None' "$output"
}

@test "fleet baseline distinguishes repeated issues and recovery" {
    local base="$BATS_TEST_TMPDIR/baseline.json"
    "$ROOT/remote_inspection.sh" --inventory "$INV" --collect --all --format json > "$base" || [ "$?" -eq 1 ]
    run "$ROOT/remote_inspection.sh" --inventory "$INV" --collect --all --format json --baseline "$base"
    [ "$status" -eq 1 ]
    python3 -c 'import json,sys; assert all(x["change"]=="repeat" for x in json.loads(sys.argv[1])["hosts"])' "$output"
    printf '%s\n' '{"schema_version":1,"hosts":[{"id":"edge-a","ssh_alias":"good","groups":["edge"]}]}' > "$INV"
    run "$ROOT/remote_inspection.sh" --inventory "$INV" --collect --all --format json --baseline "$base"
    [ "$status" -eq 0 ]
    [[ "$output" == *'"change": "recovered"'* ]]
    run "$ROOT/remote_inspection.sh" --inventory "$INV" --collect --all --format json --baseline "$base" --disk-warn 95
    [ "$status" -eq 2 ]
}

@test "macOS and WSL allow only the fleet inventory path via the unified entry point" {
    local platform
    for platform in macos wsl; do
        run bash -c 'source "$1"; dispatch_tool "$2" remote_inspection.sh --inventory "$3" --format json' _ "$ROOT/shell_tools.sh" "$platform" "$INV"
        [ "$status" -eq 0 ]
        [[ "$output" == *'"planned": 2'* ]]
        run bash -c 'source "$1"; dispatch_tool "$2" remote_inspection.sh --host user@sample --plan' _ "$ROOT/shell_tools.sh" "$platform"
        [ "$status" -eq 2 ]
    done
    [ ! -f "$FLEET_TRACE" ]
}
