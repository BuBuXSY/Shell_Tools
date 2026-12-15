#!/usr/bin/env bats

setup() {
    root="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
}

@test "fleet trends is available through the unified entry point" {
    command -v python3 >/dev/null || skip "python3 missing"
    run bash "$root/shell_tools.sh" --fleet-trends --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"--format"* ]]
}

@test "rollback preview is available through the unified entry point" {
    command -v python3 >/dev/null || skip "python3 missing"
    run bash "$root/shell_tools.sh" --rollback-center --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"preview"* ]]
}
