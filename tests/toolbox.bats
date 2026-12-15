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
    [[ "$output" == *"🍱 ShellBento · 健康仪表盘"* ]]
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
    run bash -c '
        source "$1"
        detect_platform() { echo linux; }
        main --run update_frp.sh
    ' bash "$BATS_TEST_TMPDIR/shell_tools.sh"
    [ "$status" -eq 17 ]
}

@test "toolbox detects Linux OpenWrt macOS WSL and Windows separately" {
    run bash -c '
        source "$1"
        printf "ID=ubuntu\n" > "$2/os-release"
        classify_platform Linux 6.8 "$2"
        classify_platform Linux 6.6-microsoft-standard-WSL2 "$2"
        printf "ID=\"openwrt\"\n" > "$2/os-release"
        classify_platform Linux 6.6 "$2"
        rm "$2/os-release"
        touch "$2/openwrt_release"
        classify_platform Linux 6.6 "$2"
        classify_platform Darwin 25.0 "$2"
        classify_platform MINGW64_NT-10.0 3.5 "$2"
        classify_platform FreeBSD 14 "$2"
    ' bash "$REPO_ROOT/shell_tools.sh" "$BATS_TEST_TMPDIR"
    [ "$status" -eq 0 ]
    [ "$output" = $'linux\nwsl\nopenwrt\nopenwrt\nmacos\nwindows\nunknown' ]
}

@test "toolbox filters tools and blocks Linux-only dispatch on another OS" {
    run bash -c '
        source "$1"
        detect_platform() { echo openwrt; }
        main --list --available
    ' bash "$REPO_ROOT/shell_tools.sh"
    [ "$status" -eq 0 ]
    [[ "$output" == *"update_frp.sh"* ]]
    [[ "$output" != *"kernel_optimization.sh"* ]]
    run bash -c '
        source "$1"
        detect_platform() { echo macos; }
        main --run update_frp.sh -- --help
    ' bash "$REPO_ROOT/shell_tools.sh"
    [ "$status" -eq 2 ]
    [[ "$output" == *"未启用工具 update_frp.sh"* ]]
}

@test "toolbox dispatches read-only diagnostics and preserves arguments" {
    cp "$REPO_ROOT/shell_tools.sh" "$BATS_TEST_TMPDIR/"
    local script platform expected
    for script in platform_check.sh system_health_snapshot.sh router_diagnostics.sh; do
        printf '#!/bin/bash\nprintf "%%s\\n" "${0##*/}" "$@"\n' > "$BATS_TEST_TMPDIR/$script"
    done
    for platform in linux openwrt macos wsl windows unknown; do
        case "$platform" in
            linux|macos|wsl) expected=system_health_snapshot.sh ;;
            openwrt) expected=router_diagnostics.sh ;;
            *) expected=platform_check.sh ;;
        esac
        run bash -c '
            source "$1"
            fixture_platform=$2
            detect_platform() { printf "%s\n" "$fixture_platform"; }
            main --diagnose -- --sample "two words"
        ' bash "$BATS_TEST_TMPDIR/shell_tools.sh" "$platform"
        [ "$status" -eq 0 ]
        [ "$output" = "$expected"$'\n--sample\ntwo words' ]
    done
}

@test "doctor lists all tools and rejects unregistered names" {
    run "$REPO_ROOT/shell_tools.sh" --doctor
    [ "$status" -eq 0 ]
    [[ "$output" == *"update_frp.sh"* ]]
    [[ "$output" == *"🩺 ShellBento · 运行前检查"* ]]
    [[ "$output" == *"不运行脚本，不安装依赖"* ]]
    run "$REPO_ROOT/shell_tools.sh" --doctor ../install_cert.sh
    [ "$status" -eq 2 ]
    [[ "$output" == *"未知脚本"* ]]
}

@test "doctor differentiates missing dependencies and platform restrictions" {
    run bash -c '
        source "$1"
        detect_platform() { echo openwrt; }
        doctor_has() { [[ "$1" != ip ]]; }
        main --doctor router_diagnostics.sh
    ' bash "$REPO_ROOT/shell_tools.sh"
    [ "$status" -eq 1 ]
    [[ "$output" == *$'缺少依赖\trouter_diagnostics.sh\tip'* ]]
    run bash -c '
        source "$1"
        detect_platform() { echo macos; }
        main --doctor update_frp.sh
    ' bash "$REPO_ROOT/shell_tools.sh"
    [ "$status" -eq 1 ]
    [[ "$output" == *$'未启用\tupdate_frp.sh'* ]]
}

@test "doctor accepts an OpenWrt downloader alternative and never runs target scripts" {
    cp "$REPO_ROOT/shell_tools.sh" "$BATS_TEST_TMPDIR/"
    printf '#!/bin/sh\nexit 42\n' > "$BATS_TEST_TMPDIR/update_frp.sh"
    chmod +x "$BATS_TEST_TMPDIR/update_frp.sh"
    run bash -c '
        source "$1"
        detect_platform() { echo openwrt; }
        doctor_has() { [[ "$1" == sh || "$1" == uclient-fetch ]]; }
        main --doctor update_frp.sh
    ' bash "$BATS_TEST_TMPDIR/shell_tools.sh"
    [ "$status" -eq 0 ]
    [[ "$output" == *$'基础检查通过\tupdate_frp.sh'* ]]
    run bash -c '
        source "$1"
        detect_platform() { echo openwrt; }
        main --doctor router_diagnostics.sh
    ' bash "$BATS_TEST_TMPDIR/shell_tools.sh"
    [ "$status" -eq 1 ]
    [[ "$output" == *$'文件缺失或不可读\trouter_diagnostics.sh'* ]]
}
