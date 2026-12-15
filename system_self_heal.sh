#!/usr/bin/env bash
# 🩹 ShellBento 故障自愈助手脚本工具
# 功能：只读诊断；对单一允许的 TuneD 工作流支持备份、确认、验证及回滚
# 🍱 项目：ShellBento
# 🧭 使用边界：默认不修改。只操作本机；不接收任意命令，不自动重启服务。
# By: BuBuXSY
# Version: 2026-12-15
set -euo pipefail
usage() {
    cat <<'USAGE'
🩹 ShellBento | 系统巡检与受控修复
  system_self_heal.sh [--plan] [--format text|json] [--strict]
  system_self_heal.sh --workflow tuned-balanced [--apply]
  system_self_heal.sh --rollback BACKUP_ID [--apply]
默认仅巡检。--strict: 0 正常；1 有告警/数据不足；3 严重。
2 参数错误；3 变更被阻止；4 事务执行、验证或审计失败。
应用/回滚均需交互终端输入 APPLY。不会执行任意命令。
USAGE
}
format=text strict=0 apply=0 workflow='' rollback=''
while (( $# )); do
    case "$1" in
        --plan) shift ;;
        --format) (( $# >= 2 )) || { usage >&2; exit 2; }; format=$2; shift 2 ;;
        --strict) strict=1; shift ;;
        --apply) apply=1; shift ;;
        --workflow|--rollback)
            (( $# >= 2 )) && [[ -z "$workflow$rollback" ]] || { usage >&2; exit 2; }
            if [[ "$1" == --workflow ]]; then
                [[ "$2" == tuned-balanced ]] || { usage >&2; exit 2; }
                workflow=$2
            else
                [[ "$2" =~ ^tuned\.[A-Za-z0-9]{6}$ ]] || { usage >&2; exit 2; }
                rollback=$2
            fi
            shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) printf '未知参数: %s\n' "$1" >&2; exit 2 ;;
    esac
done
[[ "$format" == text || "$format" == json ]] || { printf '%s\n' '无效输出格式' >&2; exit 2; }
if [[ -n "$workflow$rollback" ]]; then
    [[ "$format" == text && "$strict" -eq 0 ]] || { usage >&2; exit 2; }
    lib_dir="$(cd "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)/lib"
    [[ -r "$lib_dir/adaptive_optimize.sh" && -r "$lib_dir/heal_workflow.sh" ]] ||
        { printf '%s\n' '此工作流需要完整 ShellBento 仓库。' >&2; exit 3; }
    # shellcheck source=lib/adaptive_optimize.sh
    source "$lib_dir/adaptive_optimize.sh"
    # shellcheck source=lib/heal_workflow.sh
    source "$lib_dir/heal_workflow.sh"
    if (( apply )); then
        rc=0
        if [[ -n "$workflow" ]]; then heal_transaction apply || rc=$?
        else heal_transaction rollback "$rollback" || rc=$?; fi
        if (( rc == 0 || rc == 4 )); then
            printf '%s\n' '🔎 再巡检（只读）：'
            bash "${BASH_SOURCE[0]}" --plan || printf '%s\n' '再巡检不可用；请单独运行只读巡检。' >&2
        fi
        exit "$rc"
    elif [[ -n "$workflow" ]]; then heal_plan_profile
    else
        heal_backend && heal_read_backup "$rollback" &&
            [[ "$(opt_tuned_current)" == "$HEAL_AFTER" ]] ||
            { opt_err '无有效备份或配置已变化，拒绝覆盖。'; exit 3; }
        printf 'Rollback preview: %s -> %s | Backup ID: %s\n' "$HEAL_AFTER" "$HEAL_BEFORE" "$rollback"
    fi
    exit 0
fi
(( ! apply )) || { usage >&2; exit 2; }

load=$(LC_ALL=C awk 'NR==1{print $1}' /proc/loadavg 2>/dev/null) || load=unknown
disk=$(LC_ALL=C df -P / 2>/dev/null | awk 'NR==2{gsub(/%/,"",$5); print $5}') || disk=unknown
mem=$(LC_ALL=C free -m 2>/dev/null | awk '/^Mem:/ && $2~/^[0-9]+$/ && $3~/^[0-9]+$/{print $3 "/" $2 "MB"}') || mem=unavailable
[[ "$load" =~ ^[0-9]+([.][0-9]+)?$ ]] || load=unknown
[[ "$disk" =~ ^(0|[1-9][0-9]{0,2})$ ]] || disk=unknown
[[ -n "$mem" ]] || mem=unavailable
failed_services=null
if command -v systemctl >/dev/null 2>&1; then
    failed_services=$(LC_ALL=C systemctl --failed --no-legend --no-pager --plain 2>/dev/null | awk 'NF{count++} END{print count+0}') || failed_services=null
fi
level=0 issues=()
if [[ "$disk" == unknown || "$load" == unknown || "$mem" == unavailable || "$failed_services" == null ]]; then
    issues+=(incomplete_data); level=1
fi
if [[ "$load" != unknown ]] && LC_ALL=C awk -v sample_load="$load" 'BEGIN{exit !(sample_load>=4)}'; then issues+=(load_high); level=1; fi
if [[ "$failed_services" != null && "$failed_services" -gt 0 ]]; then issues+=(failed_services); level=1; fi
if [[ "$disk" != unknown && "$disk" -ge 90 ]]; then issues+=(root_disk_critical); level=3; fi
case "$level" in
    3) severity=critical; recommendation='先检查根分区大文件与缓存；不自动清理。' ;;
    1) severity=warning; recommendation='检查告警项或缺失指标，再决定是否处理。' ;;
    *) severity=ok; recommendation='未触发本巡检的阈值。' ;;
esac
if [[ "$format" == json ]]; then
    printf '{"schema_version":1,"severity":"%s","load":"%s","root_disk_percent":"%s","memory":"%s","failed_services":%s,"mutations":"none","recommendation":"%s","issues":[' \
        "$severity" "$load" "$disk" "$mem" "$failed_services" "$recommendation"
    sep=''
    for issue in "${issues[@]}"; do printf '%s"%s"' "$sep" "$issue"; sep=','; done
    printf ']}\n'
else
    ui="$(dirname -- "${BASH_SOURCE[0]}")/lib/shell_tools_ui.sh"
    if [[ -r "$ui" ]]; then
        # shellcheck source=lib/shell_tools_ui.sh
        source "$ui"
        st_ui_init auto
        st_info "🩺 ShellBento | $severity"
    else
        printf '🩺 ShellBento | %s\n' "$severity"
    fi
    printf 'Load: %s | Root disk: %s | Memory: %s | Failed services: %s\n' "$load" "$disk" "$mem" "$failed_services"
    if (( level )); then printf 'Issues: %s\n' "${issues[*]}"; fi
    printf '%s\n' "$recommendation"
fi
if (( strict )); then exit "$level"; fi
