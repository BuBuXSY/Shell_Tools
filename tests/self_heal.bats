#!/usr/bin/env bats

setup() {
    ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd -P)"
    FIX="$BATS_TEST_TMPDIR/heal"
    mkdir -p "$FIX"
}

@test "self-heal default is read-only and its strict result preserves critical severity" {
    cat > "$FIX/df" <<'SH'
#!/bin/sh
printf 'Filesystem Blocks Used Available Capacity Mounted\nfoo 100 93 7 93%% /\n'
SH
    cat > "$FIX/systemctl" <<'SH'
#!/bin/sh
printf 'sample.service loaded failed failed\n'
SH
    chmod +x "$FIX/df" "$FIX/systemctl"
    run env PATH="$FIX:$PATH" "$ROOT/system_self_heal.sh" --plan --format json --strict
    [ "$status" -eq 3 ]
    node -e 'const v=JSON.parse(process.argv[1]); if(v.schema_version!==1||v.severity!=="critical"||v.mutations!=="none"||v.failed_services!==1||!v.issues.includes("failed_services"))process.exit(1)' "$output"
    run "$ROOT/system_self_heal.sh" --apply
    [ "$status" -eq 2 ]
    run "$ROOT/system_self_heal.sh" --rollback ../../bad
    [ "$status" -eq 2 ]
}

@test "TuneD workflow previews without writes, then applies and rolls back with structured audit" {
    run bash "$BATS_TEST_DIRNAME/fixtures/heal_workflow.sh" "$ROOT" "$FIX" roundtrip
    [ "$status" -eq 0 ]
    [[ "$output" == *"Result: verified"* ]]
}

@test "TuneD workflow refuses unaudited writes, restores on verify failure and blocks stale undo" {
    run bash "$BATS_TEST_DIRNAME/fixtures/heal_workflow.sh" "$ROOT" "$FIX" guards
    [ "$status" -eq 0 ]
    [[ "$output" == *"Result: reverted"* ]]
}
