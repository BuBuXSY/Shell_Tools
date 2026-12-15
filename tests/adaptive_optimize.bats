#!/usr/bin/env bats

setup() {
    REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd -P)"
    FIXTURE="$BATS_TEST_TMPDIR/system"
    mkdir -p "$FIXTURE"
}

@test "optimize detects the platform, defaults to read-only and refuses blind apply" {
    run "$REPO_ROOT/shell_tools.sh" --optimize
    [ "$status" -eq 0 ]
    [[ "$output" == *"ShellBento · 自适应优化"* ]]
    [[ "$output" == *"逻辑 CPU"* ]]
    run "$REPO_ROOT/shell_tools.sh" --optimize --apply
    [ "$status" -eq 2 ]
    [[ "$output" == *"必须明确选择一项"* ]]
    run "$REPO_ROOT/shell_tools.sh" --optimize --download-kbps 12345
    [ "$status" -eq 2 ]
}

@test "WSL baseline deliberately avoids Linux host tuning" {
    run bash -c 'source "$1"; optimize_main wsl' bash "$REPO_ROOT/lib/adaptive_optimize.sh"
    [ "$status" -eq 0 ]
    [[ "$output" == *"WSL 仅提供来宾基线"* ]]
}

@test "OpenWrt change is backed up, verified and reversible in an isolated SQM fixture" {
    run bash -c '
        source "$1"
        source "$2"
        load_sqm_fixture "$3"
        opt_sqm_apply wan 22000 7000 || exit 10
        [[ "$(opt_sqm_get wan.download)" == 22000 && "$(opt_sqm_get wan.upload)" == 7000 ]] || exit 11
        backups=("$OPT_STATE"/sqm.*)
        opt_sqm_restore "${backups[0]}" || exit 12
        [[ "$(opt_sqm_get wan.download)" == 10000 && "$(opt_sqm_get wan.upload)" == 3000 ]] || exit 13
        [[ ! -e "$OPT_STATE/sqm.lock" ]]
    ' bash "$REPO_ROOT/lib/adaptive_optimize.sh" "$BATS_TEST_DIRNAME/fixtures/sqm_adaptive.sh" "$FIXTURE"
    [ "$status" -eq 0 ]
    [[ "$output" == *"接口队列和配置速率已核对"* ]]
    [[ "$output" == *"已恢复 SQM"* ]]
}

@test "OpenWrt rolls back a failed SQM restart and refuses hardware offload" {
    run bash -c '
        source "$1"
        source "$2"
        load_sqm_fixture "$3"
        touch "$3/fail-next"
        if opt_sqm_apply wan 22000 7000; then exit 10; fi
        [[ "$(opt_sqm_get wan.download)" == 10000 ]] || exit 11
        touch "$3/hw-offload"
        if opt_sqm_apply wan 23000 8000; then exit 12; fi
        [[ "$(opt_sqm_get wan.download)" == 10000 ]]
    ' bash "$REPO_ROOT/lib/adaptive_optimize.sh" "$BATS_TEST_DIRNAME/fixtures/sqm_adaptive.sh" "$FIXTURE"
    [ "$status" -eq 0 ]
    [[ "$output" == *"已恢复原 SQM 配置"* ]]
    [[ "$output" == *"检测到流量卸载"* ]]
}

@test "TuneD keeps the hardware recommendation and can restore its previous profile" {
    run bash -c '
        source "$1"
        OPT_STATE="$2/state"
        live="$2/tuned"
        printf "balanced\n" > "$live"
        opt_is_linux() { return 0; }
        opt_root() { return 0; }
        opt_confirm() { return 0; }
        opt_has() { [[ "$1" == tuned-adm ]]; }
        tuned-adm() {
            case "$1" in
                active) printf "Current active profile: %s\n" "$(cat "$live")" ;;
                profile) printf "%s\n" "$2" > "$live" ;;
                recommend) echo virtual-guest ;;
                verify) return 0 ;;
            esac
        }
        if opt_tuned_apply throughput-performance; then exit 10; fi
        opt_tuned_apply virtual-guest || exit 11
        [[ "$(cat "$live")" == virtual-guest ]] || exit 12
        backups=("$OPT_STATE"/tuned.*)
        opt_restore "${backups[0]}" || exit 13
        [[ "$(cat "$live")" == balanced ]]
    ' bash "$REPO_ROOT/lib/adaptive_optimize.sh" "$FIXTURE"
    [ "$status" -eq 0 ]
    [[ "$output" == *"不是本机 TuneD 推荐项"* && "$output" == *"已撤销此项优化"* ]]
}

@test "Finder absent preference is restored instead of being forced false" {
    run bash -c '
        source "$1"
        OPT_PROFILE_STATE="$2/state"
        live="$2/finder"
        opt_is_mac() { return 0; }
        opt_root() { return 1; }
        opt_confirm() { return 0; }
        defaults() {
            case "$1" in
                read-type)
                    if [[ -f "$live" ]]; then printf "Type is boolean\n"; else printf "does not exist\n" >&2; return 1; fi ;;
                read) cat "$live" ;;
                write) if [[ "$5" == true ]]; then printf "1\n"; else printf "0\n"; fi > "$live" ;;
                delete) rm -f -- "$live" ;;
            esac
        }
        opt_finder_apply || exit 10
        [[ "$(cat "$live")" == 1 ]] || exit 11
        backups=("$OPT_PROFILE_STATE"/finder.*)
        opt_restore "${backups[0]}" || exit 12
        [[ ! -e "$live" ]]
    ' bash "$REPO_ROOT/lib/adaptive_optimize.sh" "$FIXTURE"
    [ "$status" -eq 0 ]
    [[ "$output" == *"已撤销此项优化"* ]]
}

@test "OpenWrt SQM preview exposes blockers and never attempts to write" {
    run bash -c '
        source "$1"
        source "$2"
        load_sqm_fixture "$3"
        opt_confirm() { echo unexpected-confirm; return 1; }
        opt_sqm_restart() { echo unexpected-restart; return 1; }
        preview() { optimize_main openwrt --sqm wan --download-kbps 22000 --upload-kbps 7000; }
        preview || exit 10
        for blocker in pending hw-offload no-live-qdisc; do
            touch "$3/$blocker"
            if preview; then exit 11; fi
            rm -f "$3/$blocker"
        done
        [[ "$(opt_sqm_get wan.download)" == 10000 ]] && [[ ! -d "$3/backups" ]]
    ' bash "$REPO_ROOT/lib/adaptive_optimize.sh" "$BATS_TEST_DIRNAME/fixtures/sqm_adaptive.sh" "$FIXTURE"
    [ "$status" -eq 0 ]
    [[ "$output" == *"sqm.wan"* && "$output" == *"当前具备 SQM 调整条件"* ]]
    [[ "$output" == *"未提交的变更"* && "$output" == *"检测到流量卸载"* && "$output" == *"未发现预期的 SQM 根队列"* ]]
    [[ "$output" != *"unexpected-"* ]]
}

@test "OpenWrt SQM restore refuses to overwrite a newer configuration" {
    run bash -c '
        source "$1"
        source "$2"
        load_sqm_fixture "$3"
        opt_sqm_apply wan 22000 7000 || exit 10
        backups=("$OPT_STATE"/sqm.*)
        printf "download=24000\nupload=7000\n" > "$OPT_CONFIG"
        if opt_sqm_restore "${backups[0]}"; then exit 11; fi
        [[ "$(opt_sqm_get wan.download)" == 24000 && ! -e "$OPT_STATE/sqm.lock" ]]
    ' bash "$REPO_ROOT/lib/adaptive_optimize.sh" "$BATS_TEST_DIRNAME/fixtures/sqm_adaptive.sh" "$FIXTURE"
    [ "$status" -eq 0 ]
    [[ "$output" == *"拒绝覆盖"* ]]
}
