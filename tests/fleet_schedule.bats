#!/usr/bin/env bats

setup() {
    command -v python3 >/dev/null || skip 'Python 3 required'
    ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd -P)"
    export TRACE="$BATS_TEST_TMPDIR/ssh.trace"
    export SNAPSHOT="$BATS_TEST_TMPDIR/snapshot.json"
    CFG="$BATS_TEST_TMPDIR/schedule.json"
    STATE="$BATS_TEST_TMPDIR/state"
    mkdir -m 700 "$STATE"
    mkdir "$BATS_TEST_TMPDIR/bin"
    export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
    cat > "$BATS_TEST_TMPDIR/bin/ssh" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$TRACE"
cat "$SNAPSHOT"
SH
    chmod +x "$BATS_TEST_TMPDIR/bin/ssh"
    printf '%s\n' '{"schema_version":1,"hosts":[{"id":"one","ssh_alias":"example-one","groups":["lab"]}]}' > "$BATS_TEST_TMPDIR/hosts.json"
    printf '%s\n' '{"schema_version":1,"inventory":"hosts.json","group":"lab","state_dir":"state"}' > "$CFG"
}

snapshot() {
    printf '{"schema_version":1,"platform":"linux","memory_kb":{"used_percent":%s},"system_disk_kb":{"used_percent":30},"warnings":[]}\n' "$1" > "$SNAPSHOT"
}

@test "schedule preview neither connects nor writes state" {
    run python3 "$ROOT/lib/fleet_schedule.py" --config "$CFG"
    [ "$status" -eq 0 ]
    [[ "$output" == *offline_preview* && "$output" == *'"one"'* ]]
    [ ! -e "$TRACE" ]
    [ ! -e "$STATE/fleet.lock" ]
    [ ! -e "$STATE/fleet-state.json" ]
}

@test "schedule emits only confirmed state changes and keeps local event history" {
    snapshot 40
    run python3 "$ROOT/lib/fleet_schedule.py" --config "$CFG" --run
    [ "$status" -eq 0 ]
    [ -z "$output" ]
    snapshot 95
    run python3 "$ROOT/lib/fleet_schedule.py" --config "$CFG" --run
    [ "$status" -eq 0 ]
    [ -z "$output" ]
    run python3 "$ROOT/lib/fleet_schedule.py" --config "$CFG" --run
    [ "$status" -eq 0 ]
    [[ "$output" == *'"event": "new_issue"'* ]]
    run python3 "$ROOT/lib/fleet_schedule.py" --config "$CFG" --run
    [ -z "$output" ]
    snapshot 45
    run python3 "$ROOT/lib/fleet_schedule.py" --config "$CFG" --run
    [ -z "$output" ]
    run python3 "$ROOT/lib/fleet_schedule.py" --config "$CFG" --run
    [ "$status" -eq 0 ]
    [[ "$output" == *'"event": "recovered"'* ]]
    python3 -c 'import json,os,sys; p=sys.argv[1]; s=json.load(open(p)); assert os.stat(p).st_mode & 0o777 == 0o600; assert [e["event"] for e in s["events"]]==["new_issue","recovered"]' "$STATE/fleet-state.json"
}

@test "schedule refuses to overwrite linked state or collect after policy changes" {
    snapshot 40
    ln -s "$BATS_TEST_TMPDIR/outside" "$STATE/fleet-state.json"
    run python3 "$ROOT/lib/fleet_schedule.py" --config "$CFG" --run
    [ "$status" -eq 2 ]
    [ ! -e "$TRACE" ]
    [ ! -e "$BATS_TEST_TMPDIR/outside" ]
    rm "$STATE/fleet-state.json"
    run python3 "$ROOT/lib/fleet_schedule.py" --config "$CFG" --run
    [ "$status" -eq 0 ]
    cp "$STATE/fleet-state.json" "$BATS_TEST_TMPDIR/before"
    rm "$TRACE"
    printf '%s\n' '{"schema_version":1,"inventory":"hosts.json","group":"lab","state_dir":"state","disk_warn":80}' > "$CFG"
    run python3 "$ROOT/lib/fleet_schedule.py" --config "$CFG" --run
    [ "$status" -eq 2 ]
    [[ "$output" == *"targets or policy changed"* ]]
    [ ! -e "$TRACE" ]
    cmp "$STATE/fleet-state.json" "$BATS_TEST_TMPDIR/before"
}

@test "schedule drops pending confirmations after a long gap and skips overlap" {
    snapshot 95
    run python3 "$ROOT/lib/fleet_schedule.py" --config "$CFG" --run
    [ "$status" -eq 0 ]
    python3 -c 'import json,sys; p=sys.argv[1]; x=json.load(open(p)); x["last_epoch"]=0; open(p,"w").write(json.dumps(x))' "$STATE/fleet-state.json"
    run python3 "$ROOT/lib/fleet_schedule.py" --config "$CFG" --run
    [ "$status" -eq 0 ]
    [ -z "$output" ]
    rm "$TRACE"
    run python3 -c '
import fcntl,subprocess,sys
with open(sys.argv[1], "r+b") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    sys.exit(subprocess.call([sys.executable, sys.argv[2], "--config", sys.argv[3], "--run"]))
' "$STATE/fleet.lock" "$ROOT/lib/fleet_schedule.py" "$CFG"
    [ "$status" -eq 0 ]
    [ -z "$output" ]
    [ ! -e "$TRACE" ]
}
