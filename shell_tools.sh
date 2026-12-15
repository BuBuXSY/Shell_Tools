#!/usr/bin/env bash
# ====================================================
# MIT License
# Copyright (c) 2025 BuBuXSY
# See LICENSE for full text.
# ====================================================
# 🍱 ShellBento 交互式工具台脚本 🧪
# 功能：集中浏览、配置并运行仓库中的运维脚本
# 🍱 项目：ShellBento
# 🧭 使用边界：识别平台并筛选工具；--doctor 不执行工具，--run 会传递参数。
# By: BuBuXSY
# Version: 2026-09-29
# ====================================================

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
if [[ -r "$SCRIPT_DIR/lib/shell_tools_ui.sh" ]]; then
    # shellcheck source=lib/shell_tools_ui.sh
    source "$SCRIPT_DIR/lib/shell_tools_ui.sh"
    st_ui_init
else
    ST_UI_CYAN=''; ST_UI_BOLD=''; ST_UI_RESET=''; ST_UI_RED=''; ST_UI_GREEN=''; ST_UI_YELLOW=''
fi

SCRIPTS=(
    Auto_Upgrade_Nginx.sh collect_repeat_dns.sh disk_usage_analyzer.sh
    enhanced-doh-test.sh install_cert.sh kernel_optimization.sh
    nginx_access_analyzer.sh search_ip.sh server_security_audit.sh
    server_status_report.sh shell_tools_lint.sh ssl_cert_monitor.sh
    system_config_backup.sh system_health_snapshot.sh platform_check.sh cleanup_junk.sh update_Country.sh update_frp.sh
    server_benchmark.sh router_diagnostics.sh shell_security_scan.sh system_self_heal.sh remote_inspection.sh
)
CATEGORIES=(
    system network inspect network system system inspect inspect inspect
    inspect inspect inspect system inspect inspect system network system
    inspect network inspect system network
)
RISKS=(
    change change read read change change read read read read read read change read read change change change
    read read read read read
)
LABELS=(
    '升级 Nginx' '分析重复 DNS' '磁盘空间分析' 'DoH 节点测试'
    '申请/续期证书' '内核参数优化' 'Nginx 访问分析' '高频 IP 分析'
    '安全巡检' '服务器状态报告' '仓库自检' '证书有效期巡检'
    '系统配置备份' '系统健康快照' '平台适配检查' '垃圾缓存清理' '更新 GeoIP 数据库' 'FRP 安装/升级'
    '性能基准测试' '软路由诊断' 'Shell 安全扫描' '故障自愈助手' '远程巡检中心'
)

usage() {
    cat <<'EOF'
🍱 ShellBento · 终端运维工具箱

用法:
  ./shell_tools.sh                    打开交互式工具台（需要终端）
  ./shell_tools.sh --platform         输出检测到的平台
  ./shell_tools.sh --list             列出全部已登记工具
  ./shell_tools.sh --list --available 只列出当前平台支持的工具
  ./shell_tools.sh --diagnose         自动选择当前平台的只读诊断
  ./shell_tools.sh --doctor [SCRIPT]  检查工具的平台、文件与基础依赖
  ./shell_tools.sh --optimize         读取本机配置并列优化计划
  ./shell_tools.sh --setup-terminal   可选新机终端配置向导
  ./shell_tools.sh --dashboard [--format text|json|markdown]  查看健康总览
  ./shell_tools.sh --fleet-trends --help          对比本地多主机巡检报告
  ./shell_tools.sh --rollback-center --help      查看备份并预览恢复
  ./shell_tools.sh --watch [秒数]                实时刷新仪表盘
  ./shell_tools.sh --run SCRIPT -- [ARGS...]
  ./shell_tools.sh --help

--run 只接受本仓库登记且适配当前平台的脚本名；参数原样传递。
EOF
}

find_script() {
    local wanted=$1 i
    for i in "${!SCRIPTS[@]}"; do
        if [[ "${SCRIPTS[$i]}" == "$wanted" ]]; then
            printf '%s\n' "$i"
            return 0
        fi
    done
    return 1
}

# Keep detection separate from dispatch so release-file and kernel variants
# can be tested without changing host files.
classify_platform() {
    case "$1" in
        Darwin) printf 'macos\n' ;;
        Linux)
            if [[ -f "$3/openwrt_release" ]] ||
                grep -Eq '^ID=("openwrt"|openwrt)$' "$3/os-release" 2>/dev/null; then
                printf 'openwrt\n'
            else
                case "$2" in
                    *[Mm]icrosoft*|*[Ww][Ss][Ll]*) printf 'wsl\n' ;;
                    *) printf 'linux\n' ;;
                esac
            fi ;;
        MINGW*|MSYS*|CYGWIN*) printf 'windows\n' ;;
        *) printf 'unknown\n' ;;
    esac
}

detect_platform() {
    local os kernel=''
    os=$(uname -s 2>/dev/null || true)
    if [[ "$os" == Linux ]]; then kernel=$(uname -r 2>/dev/null || true); fi
    classify_platform "$os" "$kernel" /etc
}

supports_tool() {
    case "$1:$2" in
        *:platform_check.sh|linux:*) return 0 ;;
        macos:system_health_snapshot.sh|openwrt:system_health_snapshot.sh|wsl:system_health_snapshot.sh) return 0 ;;
        macos:disk_usage_analyzer.sh|macos:ssl_cert_monitor.sh|macos:cleanup_junk.sh) return 0 ;;
        openwrt:router_diagnostics.sh|openwrt:update_frp.sh|openwrt:cleanup_junk.sh) return 0 ;;
        macos:enhanced-doh-test.sh|openwrt:enhanced-doh-test.sh|wsl:enhanced-doh-test.sh) return 0 ;;
        macos:shell_tools_lint.sh|wsl:shell_tools_lint.sh|wsl:disk_usage_analyzer.sh) return 0 ;;
        *) return 1 ;;
    esac
}

list_scripts() {
    local platform=${1:-} i
    for i in "${!SCRIPTS[@]}"; do
        if [[ -n "$platform" ]] && ! supports_tool "$platform" "${SCRIPTS[$i]}"; then continue; fi
        printf '%s\t%s\t%s\t%s\n' "${CATEGORIES[$i]}" "${RISKS[$i]}" "${SCRIPTS[$i]}" "${LABELS[$i]}"
    done
}

dashboard() {
    local format=${1:-text} load=null mem=null total='' available='' cpus='' disk kernel score=100 disk_num mem_label display_load
    local load_pattern='^(0|[1-9][0-9]*)([.][0-9]+)?$' disk_pattern='^(0|[1-9][0-9]*)%$'
    local LC_ALL=C
    export LC_ALL
    if [[ "$(uname -s)" == Darwin ]]; then
        load=$(sysctl -n vm.loadavg 2>/dev/null | awk '{gsub(/[{}]/, ""); print $1}' || true)
        cpus=$(sysctl -n hw.logicalcpu 2>/dev/null || true)
        total=$(sysctl -n hw.memsize 2>/dev/null | awk '{printf "%.0f", $1 / 1024}' || true)
        available=$(vm_stat 2>/dev/null | awk '
            NR == 1 { for (i=1; i<NF; i++) if ($i=="of") page=$(i+1) }
            /Pages (free|inactive|speculative):/ { pages+=$3 }
            END { if (page>0) printf "%.0f", pages*page/1024 }
        ' || true)
    else
        load=$(awk 'NR==1 {print $1}' /proc/loadavg 2>/dev/null || true)
        cpus=$(getconf _NPROCESSORS_ONLN 2>/dev/null || true)
        read -r total available <<< "$(awk '
            /MemTotal:/ {total=$2} /MemAvailable:/ {available=$2}
            END {print total, available}
        ' /proc/meminfo 2>/dev/null || true)"
    fi
    disk=$(df -P / 2>/dev/null | awk 'NR==2 {print $5}' || true)
    kernel=$(uname -r 2>/dev/null || true)
    disk_num=${disk%%%}
    [[ "$load" =~ $load_pattern ]] || load=null
    [[ "$disk" =~ $disk_pattern ]] || disk=unknown
    if [[ "$available" =~ ^[0-9]+$ && "$total" =~ ^[1-9][0-9]*$ ]]; then
        mem=$((available / 1024))
    fi
    if [[ "$load" == null || "$mem" == null || "$disk" == unknown || ! "$cpus" =~ ^[1-9][0-9]*$ ]]; then
        score=null
    else
        if (( disk_num >= 80 )); then score=$((score - 25)); fi
        if (( available * 10 <= total )); then score=$((score - 25)); fi
        if awk -v current_load="$load" -v cpus="$cpus" 'BEGIN {exit !(current_load>=cpus)}'; then score=$((score - 25)); fi
    fi
    if [[ "$format" == json ]]; then
        kernel=${kernel//\\/\\\\}
        kernel=${kernel//\"/\\\"}
        printf '{"health_score":%s,"load":%s,"memory_available_mb":%s,"root_disk":"%s","kernel":"%s","modules":%s}\n' \
            "$score" "$load" "$mem" "$disk" "${kernel:-unknown}" "${#SCRIPTS[@]}"
        return
    fi
    display_load=${load/null/未知}
    mem_label='未知'
    [[ "$mem" == null ]] || mem_label="$mem MB"
    if [[ "$score" == null ]]; then score='未知'; else score="$score/100"; fi
    if [[ "$format" == markdown ]]; then
        # shellcheck disable=SC2016
        printf '| 指标 | 当前值 |\n| --- | --- |\n| 健康评分 | %s |\n| 负载 | %s |\n| 可用内存 | %s |\n| 根分区 | %s |\n| 内核 | `%s` |\n| 工具模块 | %s |\n' \
            "$score" "$display_load" "$mem_label" "$disk" "${kernel:-未知}" "${#SCRIPTS[@]}"
    else
        printf '\n%s🍱 ShellBento · 健康仪表盘%s\n' "$ST_UI_CYAN$ST_UI_BOLD" "$ST_UI_RESET"
        printf '📈 负载 %s  💾 可用内存 %s  💽 根分区 %s\n⚙️  内核 %s\n💚 健康评分 %s  🧰 工具模块 %s 个\n' \
            "$display_load" "$mem_label" "$disk" "${kernel:-未知}" "$score" "${#SCRIPTS[@]}"
    fi
}

watch_dashboard() {
    local interval="${1:-2}"
    [[ "$interval" =~ ^[1-9][0-9]*$ ]] || { printf '刷新间隔必须是正整数秒\n' >&2; return 2; }
    [[ -t 1 ]] || { printf '--watch 需要终端；可使用 --dashboard --format json 做自动化采集。\n' >&2; return 2; }
    while :; do
        printf '\033[H\033[2J'
        dashboard
        printf '\n%s⏱️ 每 %ss 刷新；按 Ctrl-C 退出%s\n' "$ST_UI_YELLOW" "$interval" "$ST_UI_RESET"
        sleep "$interval"
    done
}

read_value() {
    local prompt=$1 default=$2 value
    if ! read -r -p "$prompt [$default]: " value; then return 1; fi
    printf '%s' "${value:-$default}"
}

configure_command() {
    local name=$1 value
    CMD=("$SCRIPT_DIR/$name")
    ENV_ARGS=()
    case "$name" in
        Auto_Upgrade_Nginx.sh)
            value=$(read_value '版本通道 (stable/mainline)' stable) || return 1
            [[ "$value" == stable || "$value" == mainline ]] || return 2
            CMD+=(--channel "$value") ;;
        collect_repeat_dns.sh)
            value=$(read_value '配置文件' "$SCRIPT_DIR/dns_monitor.conf") || return 1
            CMD+=(--config "$value") ;;
        disk_usage_analyzer.sh)
            value=$(read_value '扫描目录（空格分隔）' '/') || return 1
            ENV_ARGS+=("TARGETS=$value")
            value=$(read_value 'Top 数量' 15) || return 1
            [[ "$value" =~ ^[1-9][0-9]*$ ]] || return 2
            ENV_ARGS+=("TOP_N=$value") ;;
        enhanced-doh-test.sh)
            value=$(read_value '测试域名' www.google.com) || return 1
            CMD+=(--domain "$value") ;;
        install_cert.sh) ;;
        kernel_optimization.sh)
            value=$(read_value '场景 (vps/vps_low/bypass/router/sbc/baremetal)' vps) || return 1
            case "$value" in vps|vps_low|bypass|router|sbc|baremetal) ;; *) return 2 ;; esac
            CMD+=(--scene "$value") ;;
        nginx_access_analyzer.sh)
            value=$(read_value '访问日志' /var/log/nginx/access.log) || return 1
            ENV_ARGS+=("LOG_FILE=$value") ;;
        search_ip.sh)
            value=$(read_value '访问日志' /var/log/nginx/access.log) || return 1
            CMD+=(--log-file "$value" --no-push) ;;
        server_security_audit.sh) ;;
        server_status_report.sh) CMD+=(--dry-run) ;;
        shell_tools_lint.sh) ;;
        ssl_cert_monitor.sh)
            value=$(read_value '远程主机（留空仅检查本地证书）' '') || return 1
            [[ -z "$value" ]] || CMD+=(--remote-host "$value") ;;
        system_config_backup.sh)
            value=$(read_value '备份目录' /var/backups/shell_tools) || return 1
            ENV_ARGS+=("BACKUP_DIR=$value") ;;
        system_health_snapshot.sh)
            value=$(read_value '格式 (text/json)' text) || return 1
            [[ "$value" == text || "$value" == json ]] || return 2
            CMD+=(--format "$value") ;;
        platform_check.sh)
            value=$(read_value '格式 (text/json)' text) || return 1
            [[ "$value" == text || "$value" == json ]] || return 2
            if [[ "$value" == json ]]; then CMD+=(--json); fi ;;
        cleanup_junk.sh)
            value=$(read_value '保留天数' 7) || return 1
            [[ "$value" =~ ^[0-9]+$ ]] || return 2
            CMD+=(--days "$value")
            value=$(read_value '操作 (plan/run)' plan) || return 1
            case "$value" in plan|run) CMD+=("--$value") ;; *) return 2 ;; esac ;;
        update_Country.sh) ;;
        update_frp.sh)
            value=$(read_value '操作 (install/update/uninstall)' update) || return 1
            case "$value" in install|update|uninstall) ;; *) return 2 ;; esac
            CMD+=(--action "$value")
            value=$(read_value '角色 (frpc/frps)' frpc) || return 1
            [[ "$value" == frpc || "$value" == frps ]] || return 2
            CMD+=(--role "$value") ;;
        server_benchmark.sh) CMD+=(--format text) ;;
        router_diagnostics.sh) CMD+=(--format text) ;;
        shell_security_scan.sh) CMD+=("$SCRIPT_DIR" --format text) ;;
        system_self_heal.sh) CMD+=(--plan) ;;
        remote_inspection.sh)
            value=$(read_value '目标（user@host，逗号分隔）' '') || return 1
            [[ -n "$value" ]] || return 2
            CMD+=(--host "$value")
            value=$(read_value '操作 (plan/run)' plan) || return 1
            case "$value" in plan) CMD+=(--plan) ;; run) ;; *) return 2 ;; esac ;;
    esac
    return 0
}

script_shell() {
    case "${1##*/}" in update_frp.sh) printf 'sh\n' ;; *) printf 'bash\n' ;; esac
}

run_selected() {
    local i=$1 mode answer status
    printf '\n%s%s%s\n' "$ST_UI_BOLD" "${LABELS[$i]}" "$ST_UI_RESET"
    printf '▶️  1 默认运行    🎛️  2 自定义参数    📖 3 查看帮助    ↩️  0 返回\n'
    read -r -p '选择: ' mode || return 0
    case "$mode" in
        0) return 0 ;;
        3) "$(script_shell "${SCRIPTS[$i]}")" "$SCRIPT_DIR/${SCRIPTS[$i]}" --help || true; return 0 ;;
        1) CMD=("$SCRIPT_DIR/${SCRIPTS[$i]}"); ENV_ARGS=() ;;
        2) if ! configure_command "${SCRIPTS[$i]}"; then printf '参数无效或已取消\n' >&2; return 0; fi ;;
        *) printf '无效选项\n' >&2; return 0 ;;
    esac
    # Reports with optional webhooks always open in local preview mode.
    if [[ "$mode" == 1 ]]; then
        case "${SCRIPTS[$i]}" in
            cleanup_junk.sh|system_self_heal.sh) CMD+=(--plan) ;;
            remote_inspection.sh) CMD+=(--plan) ;;
            search_ip.sh) CMD+=(--no-push) ;;
            server_status_report.sh) CMD+=(--dry-run) ;;
        esac
    fi
    if [[ ! -x "${CMD[0]}" ]]; then CMD=("$(script_shell "${CMD[0]}")" "${CMD[@]}"); fi
    printf '👀 命令预览: '
    printf '%q ' env ${ENV_ARGS[@]+"${ENV_ARGS[@]}"} "${CMD[@]}"
    printf '\n'
    if [[ "${RISKS[$i]}" == change ]]; then
        read -r -p '⚠️  此操作会修改系统或文件，确认运行？[y/N] ' answer || return 0
        [[ "$answer" == y || "$answer" == Y ]] || return 0
    fi
    status=0
    env ${ENV_ARGS[@]+"${ENV_ARGS[@]}"} "${CMD[@]}" || status=$?
    printf '\n退出状态: %s\n' "$status"
    read -r -p '按 Enter 返回工具台...' answer || true
}

platform_label() {
    case "$1" in
        linux) printf '🐧 Linux' ;;
        openwrt) printf '📡 OpenWrt' ;;
        macos) printf '🍎 macOS' ;;
        wsl) printf '🪟 WSL' ;;
        windows) printf '🪟 Windows' ;;
        *) printf '🧭 未知平台' ;;
    esac
}

category_label() {
    case "$1" in
        system) printf '⚙️  系统' ;;
        network) printf '🌐 网络 / DNS' ;;
        inspect) printf '🔎 巡检' ;;
        *) printf '🧰 全部' ;;
    esac
}

interactive_menu() {
    local platform=$1 filter=all input i count visible=()
    if [[ ! -t 0 || ! -t 1 ]]; then
        printf '交互式工具台需要终端；自动化可使用 --list 或 --run。\n' >&2
        return 2
    fi
    while :; do
        case "$platform" in linux|openwrt|macos|wsl) dashboard ;; esac
        printf '\n%s%s🍱 ShellBento · 终端运维工具箱%s\n' "$ST_UI_CYAN" "$ST_UI_BOLD" "$ST_UI_RESET"
        printf '📍 平台：%s   ·   分类：%s\n' "$(platform_label "$platform")" "$(category_label "$filter")"
        printf '序号  类型  工具 / 脚本\n'
        visible=()
        count=0
        for i in "${!SCRIPTS[@]}"; do
            [[ "$filter" == all || "${CATEGORIES[$i]}" == "$filter" ]] || continue
            supports_tool "$platform" "${SCRIPTS[$i]}" || continue
            visible+=("$i")
            count=$((count + 1))
            if [[ "${RISKS[$i]}" == change ]]; then
                printf '%2d    %s⚠️  修改%s  %s · %s\n' "$count" "$ST_UI_RED" "$ST_UI_RESET" "${LABELS[$i]}" "${SCRIPTS[$i]}"
            else
                printf '%2d    %s👁 只读%s  %s · %s\n' "$count" "$ST_UI_GREEN" "$ST_UI_RESET" "${LABELS[$i]}" "${SCRIPTS[$i]}"
            fi
        done
        if (( count == 0 )); then printf '这一类没有适配当前平台的工具。\n'; fi
        printf '\n🧰 a 全部   ⚙️  s 系统   🌐 n 网络 / DNS   🔎 i 巡检\n🩺 d 运行前检查   🧭 o 自适应优化   🚪 q 退出\n'
        case "$platform" in linux|macos|wsl) printf '✨ t 新机终端向导（可选）\n' ;; esac
        read -r -p '选择序号或分类: ' input || return 0
        case "$input" in
            q|Q) return 0 ;;
            o|O)
                bash "$SCRIPT_DIR/lib/adaptive_optimize.sh" "$platform" || true
                read -r -p '↩️  按 Enter 返回工具台...' input || return 0
                continue ;;
            d|D)
                doctor_report "$platform"
                read -r -p '↩️  按 Enter 返回工具台...' input || return 0
                continue ;;

            t|T)
                case "$platform" in
                    linux|macos|wsl)
                        bash "$SCRIPT_DIR/lib/terminal_setup.sh" || printf '终端向导未全部完成，请查看上面的提示。\n' >&2
                        read -r -p '按 Enter 返回工具台...' input || return 0
                        continue ;;
                esac ;;
            a|A) filter=all; continue ;;
            s|S) filter=system; continue ;;
            n|N) filter=network; continue ;;
            i|I) filter=inspect; continue ;;
        esac
        if [[ "$input" =~ ^[0-9]+$ ]] && [[ ${#input} -le 2 ]] && (( 10#$input >= 1 && 10#$input <= count )); then
            run_selected "${visible[10#$input-1]}"
        else
            printf '无效选项\n' >&2
        fi
    done
}

doctor_has() { command -v "$1" >/dev/null 2>&1; }

doctor_groups() {
    # A slash separates interchangeable commands in the same requirement.
    # Only list dependencies exercised by the normal action, not every option.
    case "$2" in
        Auto_Upgrade_Nginx.sh) printf '%s\n' systemctl mktemp curl timeout awk grep sort tail id getent find ;;
        kernel_optimization.sh) printf '%s\n' awk sysctl nproc grep sed mktemp uname ;;
        install_cert.sh) printf '%s\n' curl openssl tar sha256sum mktemp awk grep dig/nslookup ;;
        update_Country.sh) printf '%s\n' curl sha256sum awk grep sed tail wc mktemp install flock cp mv ;;
        ssl_cert_monitor.sh) printf '%s\n' openssl date find awk sed mktemp ;;
        nginx_access_analyzer.sh) printf '%s\n' tail awk sort head grep sed tee date tr perl ;;
        system_config_backup.sh) printf '%s\n' mkdir mktemp cp tar find dirname date hostname readlink ln ;;
        update_frp.sh)
            if [[ "$1" == openwrt ]]; then printf '%s\n' curl/wget/uclient-fetch
            else printf '%s\n' curl/wget; fi
            ;;
        enhanced-doh-test.sh) printf '%s\n' q/curl ;;
        router_diagnostics.sh) printf '%s\n' ip sysctl ;;
        system_health_snapshot.sh)
            printf '%s\n' awk df date
            if [[ "$1" == macos ]]; then printf '%s\n' sysctl vm_stat; fi
            ;;
        disk_usage_analyzer.sh) printf '%s\n' find awk sort du df ;;
        platform_check.sh) printf '%s\n' uname ;;
        shell_tools_lint.sh) printf '%s\n' grep sed ;;
    esac
}

doctor_action_hint() {
    case "$1" in
        linux|wsl) printf '用发行版包管理器查询对应软件包；命令名不一定等于包名。\n' ;;
        macos) printf '可在 Homebrew 中查找对应工具；先确认所需版本和选项。\n' ;;
        openwrt) printf '用本机的 apk 或 opkg 查询对应软件包；先确认可用存储。\n' ;;
        *) printf '请核对平台支持与 Bash 环境。\n' ;;
    esac
}

doctor_tool() {
    local platform=$1 name=$2 dependency bin missing='' shell checked=0 available
    local alternatives=()
    if ! supports_tool "$platform" "$name"; then
        printf '未启用\t%s\t当前平台未登记支持\n' "$name"
        return 1
    fi
    if [[ ! -f "$SCRIPT_DIR/$name" || ! -r "$SCRIPT_DIR/$name" ]]; then
        printf '文件缺失或不可读\t%s\t请检查仓库副本\n' "$name"
        return 1
    fi
    shell=$(script_shell "$name")
    if ! doctor_has "$shell"; then missing=$shell; fi
    while IFS= read -r dependency; do
        [[ -n "$dependency" ]] || continue
        checked=1
        available=0
        IFS=/ read -r -a alternatives <<< "$dependency"
        for bin in "${alternatives[@]}"; do
            if doctor_has "$bin"; then available=1; break; fi
        done
        if [[ "$available" -eq 0 ]]; then missing="${missing:+$missing, }$dependency"; fi
    done < <(doctor_groups "$platform" "$name")
    if [[ -n "$missing" ]]; then
        printf '缺少依赖\t%s\t%s\n' "$name" "$missing"
        return 1
    fi
    if [[ "$checked" -eq 0 ]]; then
        printf '部分检查\t%s\t只检查了文件和解释器\n' "$name"
    else
        printf '基础检查通过\t%s\t常用命令可用\n' "$name"
    fi
}

doctor_report() {
    local platform=$1 wanted=${2:-} i result=0
    if [[ -n "$wanted" ]] && ! find_script "$wanted" >/dev/null; then
        printf '未知脚本: %s\n' "$wanted" >&2
        return 2
    fi
    printf '🩺 ShellBento · 运行前检查 | 平台: %s\n' "$platform"
    printf '状态\t工具\t详情\n'
    for i in "${!SCRIPTS[@]}"; do
        [[ -z "$wanted" || "${SCRIPTS[$i]}" == "$wanted" ]] || continue
        doctor_tool "$platform" "${SCRIPTS[$i]}" || result=1
    done
    printf '\n只检查脚本文件、解释器和常用命令；不运行脚本，不安装依赖。\n'
    printf '权限、命令版本、服务状态和参数专属依赖需按实际操作核对。\n'
    if [[ "$result" -ne 0 ]]; then doctor_action_hint "$platform"; fi
    if [[ -n "$wanted" ]]; then return "$result"; fi
    return 0
}

diagnostic_script() {
    case "$1" in
        linux|macos|wsl) printf 'system_health_snapshot.sh\n' ;;
        openwrt) printf 'router_diagnostics.sh\n' ;;
        *) printf 'platform_check.sh\n' ;;
    esac
}

dispatch_tool() {
    local platform=$1 name=$2 inventory_mode=0
    shift 2
    # Only the Python inventory mode is supported on these controllers.
    case "$platform:$name:${1:-}" in
        macos:remote_inspection.sh:--inventory|wsl:remote_inspection.sh:--inventory) inventory_mode=1 ;;
    esac
    if ! supports_tool "$platform" "$name" && (( ! inventory_mode )); then
        printf '当前平台 (%s) 未启用工具 %s；可用工具请查看 --list --available。\n' "$platform" "$name" >&2
        return 2
    fi
    local script="$SCRIPT_DIR/$name"
    if [[ -x "$script" ]]; then exec "$script" "$@"; fi
    exec "$(script_shell "$script")" "$script" "$@"
}

run_local_python() {
    local module=$1
    shift
    if command -v python3 >/dev/null 2>&1; then
        exec python3 -B "$SCRIPT_DIR/lib/$module" "$@"
    fi
    printf '此只读工具需要 Python 3；未安装任何依赖。\n' >&2
    return 2
}

main() {
    local index platform dashboard_format=text
    local script_count=${#SCRIPTS[@]} registry_count
    for registry_count in "${#CATEGORIES[@]}" "${#RISKS[@]}" "${#LABELS[@]}"; do
        if (( script_count != registry_count )); then
            printf '工具登记表长度不一致\n' >&2
            return 1
        fi
    done
    platform=$(detect_platform)
    case "${1:-}" in
        '') interactive_menu "$platform" ;;
        -h|--help) [[ $# -eq 1 ]] || return 2; usage ;;
        --platform) [[ $# -eq 1 ]] || return 2; printf '%s\n' "$platform" ;;
        --list)
            if [[ $# -eq 1 ]]; then list_scripts
            elif [[ $# -eq 2 && "$2" == --available ]]; then list_scripts "$platform"
            else usage >&2; return 2
            fi ;;
        --setup-terminal)
            shift
            case "$platform" in
                linux|macos|wsl) exec bash "$SCRIPT_DIR/lib/terminal_setup.sh" "$@" ;;
                windows) printf 'Windows 原生终端请用 PowerShell 运行 .\\setup_terminal.ps1。\n'; return 2 ;;
                *) printf '当前平台未启用终端向导：%s\n' "$platform" >&2; return 2 ;;
            esac ;;
        --optimize)
            shift
            exec bash "$SCRIPT_DIR/lib/adaptive_optimize.sh" "$platform" "$@" ;;
        --doctor)
            if [[ $# -gt 2 || ( $# -eq 2 && -z "$2" ) ]]; then usage >&2; return 2; fi
            doctor_report "$platform" "${2:-}" ;;
        --diagnose)
            shift
            [[ "${1:-}" != -- ]] || shift
            dispatch_tool "$platform" "$(diagnostic_script "$platform")" "$@" ;;
        --dashboard)
            [[ $# -le 3 ]] || { usage >&2; return 2; }
            if [[ "${2:-}" == --format ]]; then
                dashboard_format="${3:-}"
                [[ "$dashboard_format" == text || "$dashboard_format" == json || "$dashboard_format" == markdown ]] || { printf '无效输出格式: %s\n' "$dashboard_format" >&2; return 2; }
            elif [[ -n "${2:-}" ]]; then
                usage >&2; return 2
            fi
            dashboard "$dashboard_format"
            ;;
        --fleet-trends)
            shift
            run_local_python fleet_trends.py "$@" ;;
        --rollback-center)
            shift
            run_local_python rollback_center.py "$@" ;;
        --watch)
            [[ $# -le 2 ]] || { usage >&2; return 2; }
            watch_dashboard "${2:-2}"
            ;;
        --run)
            [[ $# -ge 2 ]] || { usage >&2; return 2; }
            index=$(find_script "$2") || { printf '未知脚本: %s\n' "$2" >&2; return 2; }
            shift 2
            [[ "${1:-}" != -- ]] || shift
            dispatch_tool "$platform" "${SCRIPTS[$index]}" "$@" ;;
        *) usage >&2; return 2 ;;
    esac
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
