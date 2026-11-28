#!/usr/bin/env bats

setup() {
    REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd -P)"
}

@test "toolbox lists every shell tool without executing it" {
    run "$REPO_ROOT/shell_tools.sh" --list
    [ "$status" -eq 0 ]
    [ "${#lines[@]}" -eq 23 ]
    [[ "$output" == *"install_cert.sh"* ]]
    [[ "$output" == *"system_health_snapshot.sh"* ]]
    [[ "$output" == *"platform_check.sh"* ]]
    [[ "$output" == *"cleanup_junk.sh"* ]]
    [[ "$output" == *"server_benchmark.sh"* ]]
}

@test "toolbox dashboard supports text and JSON output" {
    run "$REPO_ROOT/shell_tools.sh" --dashboard
    [ "$status" -eq 0 ]
    [[ "$output" == *"Shell_Tools 超级运维控制台"* ]]
    run "$REPO_ROOT/shell_tools.sh" --dashboard --format json
    [ "$status" -eq 0 ]
    node -e 'const v=JSON.parse(process.argv[1]); if(typeof v.health_score!=="number"||!v.kernel)process.exit(1)' "$output"
    run "$REPO_ROOT/shell_tools.sh" --dashboard --format markdown
    [ "$status" -eq 0 ]
    [[ "$output" == *"| 指标 | 当前值 |"* ]]
    run "$REPO_ROOT/shell_tools.sh" --watch 2
    [ "$status" -eq 2 ]
}

@test "network diagnostics expose structured read-only output" {
    run "$REPO_ROOT/router_diagnostics.sh" --format json
    [ "$status" -eq 0 ]
    node -e 'const v=JSON.parse(process.argv[1]); if(!v.severity||!v.recommendation)process.exit(1)' "$output"
    run "$REPO_ROOT/remote_inspection.sh" --host invalid.example --format json --plan
    [ "$status" -eq 0 ]
    [[ "$output" == *"远程巡检预览"* ]]
}

@test "toolbox rejects unregistered scripts" {
    run "$REPO_ROOT/shell_tools.sh" --run ../install_cert.sh
    [ "$status" -eq 2 ]
    [[ "$output" == *"未知脚本"* ]]
}

@test "toolbox forwards arguments to a registered script" {
    run "$REPO_ROOT/shell_tools.sh" --run system_health_snapshot.sh -- --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"--format"* ]]
}

@test "toolbox refuses interactive mode without a terminal" {
    run "$REPO_ROOT/shell_tools.sh"
    [ "$status" -eq 2 ]
    [[ "$output" == *"需要终端"* ]]
}

@test "toolbox scores equivalent samples identically in all formats" {
    for format in text json markdown; do
        run bash -c '
            source "$1"
            uname() { if [[ "$1" == -s ]]; then echo Darwin; else echo fixture; fi; }
            sysctl() {
                case "$2" in
                    vm.loadavg) echo "{ 2.25 1.0 1.0 }" ;;
                    hw.logicalcpu) echo 2 ;;
                    hw.memsize) echo 1073741824 ;;
                esac
            }
            vm_stat() { printf "Mach statistics (page size of 4096 bytes)\nPages free: 1024.\n"; }
            df() { printf "header\nroot 100 80 20 80%% /\n"; }
            dashboard "$2"
        ' bash "$REPO_ROOT/shell_tools.sh" "$format"
        [ "$status" -eq 0 ]
        case "$format" in
            json) node -e 'const v=JSON.parse(process.argv[1]); if(v.health_score!==25||v.load!==2.25||v.memory_available_mb!==4)process.exit(1)' "$output" ;;
            *) [[ "$output" == *"25/100"* ]] ;;
        esac
    done
}

@test "toolbox custom platform text format succeeds and cleanup requires an explicit run choice" {
    run bash -c '
        source "$1"
        configure_command platform_check.sh <<< "" &&
        [[ "${#CMD[@]}" -eq 1 ]] &&
        configure_command cleanup_junk.sh <<< $'"'"'7\nrun'"'"' &&
        [[ "${CMD[*]}" == *"--days 7 --run" ]]
    ' bash "$REPO_ROOT/shell_tools.sh"
    [ "$status" -eq 0 ]
}

@test "toolbox runs a registered shell script without its executable bit" {
    cp "$REPO_ROOT/shell_tools.sh" "$BATS_TEST_TMPDIR/"
    printf '#!/bin/sh\nexit 17\n' > "$BATS_TEST_TMPDIR/update_frp.sh"
    run bash "$BATS_TEST_TMPDIR/shell_tools.sh" --run update_frp.sh
    [ "$status" -eq 17 ]
}
