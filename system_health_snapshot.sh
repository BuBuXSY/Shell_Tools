#!/usr/bin/env bash
# ====================================================
# 🩺 只读系统健康快照工具
# 功能：汇总运行时间、负载、内存、磁盘、inode、监听端口和服务状态；不修改系统或发送网络请求
# 🍱 项目：ShellBento
# 🧭 使用边界：只读；支持 text/JSON，缺少平台指标时显示告警而不是编造数值。
# By: BuBuXSY
# Version: 2026-09-05
# ====================================================
set -u -o pipefail

LOAD_NUMBER_RE='^[0-9]+([.][0-9]+)?$'

# Comparing saved files is separate from hardware collection; OpenWrt does not
# need Python to capture a snapshot.
if [[ "${1:-}" == --compare ]]; then
    if (( $# != 3 )); then printf '%s\n' 'Usage: --compare BEFORE.json AFTER.json' >&2; exit 2; fi
    helper="$(dirname -- "${BASH_SOURCE[0]}")/lib/snapshot_compare.py"
    if [[ ! -r "$helper" ]] || ! command -v python3 >/dev/null 2>&1; then
        printf '%s\n' 'Snapshot comparison requires Python 3 and a full ShellBento checkout.' >&2
        exit 2
    fi
    exec python3 "$helper" -- "$2" "$3"
fi

FORMAT=text
STRICT=false
LOAD_WARN=${LOAD_WARN:-0}
MEMORY_WARN_PERCENT=${MEMORY_WARN_PERCENT:-90}
DISK_WARN_PERCENT=${DISK_WARN_PERCENT:-90}
INODE_WARN_PERCENT=${INODE_WARN_PERCENT:-90}
COLOR_MODE=${COLOR_MODE:-auto}
PROC_ROOT=${ST_HEALTH_PROC_ROOT:-/proc}
WARNINGS=()

usage() {
    cat <<'EOF'
只读系统健康快照

用法: ./system_health_snapshot.sh [--format text|json] [--strict] [--no-color] [--color=auto|always|never]

选项:
      --compare BEFORE AFTER  对比两个本地 JSON（需要 Python 3 和完整仓库）
  -f, --format FORMAT     输出 text（默认）或 json
      --strict            有告警、缺失数据或检查失败时返回 1
      --load-warn N       1 分钟负载告警阈值（0 表示关闭）
      --memory-warn-percent N  内存已用告警阈值（默认 90）
      --disk-warn-percent N    磁盘已用告警阈值（默认 90）
      --inode-warn-percent N   inode 已用告警阈值（默认 90）
      --no-color          禁用 ANSI 颜色
      --color=MODE        auto、always 或 never
      --interactive       交互选择输出格式和严格模式
  -h, --help              显示帮助

所有快照数据均为本机只读采集；JSON 始终只写 stdout。
EOF
}

while (($#)); do
    case "$1" in
        -f|--format) [[ $# -ge 2 ]] || { printf '参数 %s 缺少格式\n' "$1" >&2; exit 2; }; FORMAT=$2; shift 2 ;;
        --format=*) FORMAT=${1#*=}; shift ;;
        --strict) STRICT=true; shift ;;
        --load-warn) [[ $# -ge 2 ]] || { printf '参数 %s 缺少阈值\n' "$1" >&2; exit 2; }; LOAD_WARN=$2; shift 2 ;;
        --load-warn=*) LOAD_WARN=${1#*=}; shift ;;
        --memory-warn-percent) [[ $# -ge 2 ]] || exit 2; MEMORY_WARN_PERCENT=$2; shift 2 ;;
        --memory-warn-percent=*) MEMORY_WARN_PERCENT=${1#*=}; shift ;;
        --disk-warn-percent) [[ $# -ge 2 ]] || exit 2; DISK_WARN_PERCENT=$2; shift 2 ;;
        --disk-warn-percent=*) DISK_WARN_PERCENT=${1#*=}; shift ;;
        --inode-warn-percent) [[ $# -ge 2 ]] || exit 2; INODE_WARN_PERCENT=$2; shift 2 ;;
        --inode-warn-percent=*) INODE_WARN_PERCENT=${1#*=}; shift ;;
        --no-color) COLOR_MODE=never; shift ;;
        --color=*) COLOR_MODE=${1#*=}; shift ;;
        --interactive)
            [[ -t 0 ]] || { printf '交互模式需要终端\n' >&2; exit 2; }
            read -r -p "输出格式 text/json [$FORMAT]: " choice || exit 2
            FORMAT=${choice:-$FORMAT}
            read -r -p '告警时返回失败状态？[y/N] ' choice || exit 2
            [[ "$choice" == y || "$choice" == Y ]] && STRICT=true || STRICT=false
            shift ;;
        -h|--help) usage; exit 0 ;;
        *) printf '未知参数: %s\n' "$1" >&2; usage >&2; exit 2 ;;
    esac
done
case "$FORMAT" in text|json) ;; *) printf '无效输出格式: %s\n' "$FORMAT" >&2; exit 2;; esac
case "$COLOR_MODE" in auto|always|never) ;; *) printf '无效颜色模式: %s\n' "$COLOR_MODE" >&2; exit 2;; esac
[[ "$LOAD_WARN" =~ $LOAD_NUMBER_RE ]] || { printf '无效负载阈值\n' >&2; exit 2; }
for threshold in "$MEMORY_WARN_PERCENT" "$DISK_WARN_PERCENT" "$INODE_WARN_PERCENT"; do
    [[ "$threshold" =~ ^[0-9]+$ ]] && (( threshold <= 100 )) || { printf '百分比阈值必须为 0-100\n' >&2; exit 2; }
done

if [[ -r "${BASH_SOURCE[0]%/*}/lib/shell_tools_ui.sh" ]]; then
    # shellcheck source=lib/shell_tools_ui.sh
    source "${BASH_SOURCE[0]%/*}/lib/shell_tools_ui.sh"
    st_ui_init "$COLOR_MODE"
else
    st_info() { :; }; st_warn() { printf '[WARN] %s\n' "$1" >&2; }; st_error() { printf '[ERROR] %s\n' "$1" >&2; }
fi
warn() { WARNINGS+=("$1"); [[ "$FORMAT" == text ]] && st_warn "$1" || true; }
json_escape() { local v=$1; v=${v//\\/\\\\}; v=${v//\"/\\\"}; v=${v//$'\n'/\\n}; v=${v//$'\r'/\\r}; v=${v//$'\t'/\\t}; printf '%s' "$v"; }
read_first() { [[ -r "$1" ]] && IFS= read -r REPLY < "$1" || return 1; }

platform=unknown
case "$(uname -s)" in
    Darwin) platform=macos ;;
    Linux)
        if [[ -r /etc/openwrt_release ]] || grep -Eq '^ID=("openwrt"|openwrt)$' /etc/os-release 2>/dev/null; then
            platform=openwrt
        else
            case "$(uname -r)" in
                *[Mm]icrosoft*|*[Ww][Ss][Ll]*) platform=wsl ;;
                *) platform=linux ;;
            esac
        fi ;;
esac
captured_at=$(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || true)

uptime_seconds=null; load1=null; load5=null; load15=null; mem_total_kb=null; mem_available_kb=null; memory_used_percent=null
if [[ "$(uname -s)" == Darwin && "$PROC_ROOT" == /proc ]]; then
    boot_epoch=$(sysctl -n kern.boottime 2>/dev/null | sed -n 's/.*sec = \([0-9]*\).*/\1/p' || true)
    [[ "$boot_epoch" =~ ^[0-9]+$ ]] && uptime_seconds=$(($(date +%s) - boot_epoch)) || warn "无法读取 macOS 运行时间"
    load_values=$(sysctl -n vm.loadavg 2>/dev/null | tr -d '{}' || true)
    if [[ -n "$load_values" ]]; then read -r load1 load5 load15 <<< "$load_values"; else warn "无法读取 macOS 负载"; fi
    memory_bytes=$(sysctl -n hw.memsize 2>/dev/null || true)
    free_pages=$(vm_stat 2>/dev/null | awk '/Pages free:|Pages inactive:|Pages speculative:/ {gsub(/\./,"",$3); sum += $3} END {print sum+0}' || true)
    page_size=$(vm_stat 2>/dev/null | awk 'NR==1 {for(i=1;i<=NF;i++) if($i=="of") {print $(i+1); exit}}' || true)
    if [[ "$memory_bytes" =~ ^[0-9]+$ && "$free_pages" =~ ^[0-9]+$ && "$page_size" =~ ^[0-9]+$ && "$memory_bytes" -gt 0 ]]; then
        mem_total_kb=$((memory_bytes / 1024))
        mem_available_kb=$((free_pages * page_size / 1024))
        (( mem_available_kb > mem_total_kb )) && mem_available_kb=$mem_total_kb
        memory_used_percent=$((100 * (mem_total_kb - mem_available_kb) / mem_total_kb))
    else warn "无法读取 macOS 内存数据"; fi
else
    if read_first "$PROC_ROOT/uptime"; then uptime_seconds=${REPLY%% *}; else warn "无法读取 $PROC_ROOT/uptime"; fi
    if read_first "$PROC_ROOT/loadavg"; then read -r load1 load5 load15 _ <<< "$REPLY"; else warn "无法读取 $PROC_ROOT/loadavg"; fi
fi
if [[ "$load1" != null ]] && awk -v value="$load1" -v limit="$LOAD_WARN" 'BEGIN { exit !(limit > 0 && value >= limit) }'; then warn "1 分钟负载 $load1 达到阈值 $LOAD_WARN"; fi
if [[ "$mem_total_kb" == null && -r "$PROC_ROOT/meminfo" ]]; then
    mem_total_kb=$(grep -m1 '^MemTotal:' "$PROC_ROOT/meminfo" | tr -s ' ' | cut -d' ' -f2 || true)
    mem_available_kb=$(grep -m1 '^MemAvailable:' "$PROC_ROOT/meminfo" | tr -s ' ' | cut -d' ' -f2 || true)
    if [[ "$mem_total_kb" =~ ^[0-9]+$ && "$mem_available_kb" =~ ^[0-9]+$ && "$mem_total_kb" -gt 0 ]]; then
        memory_used_percent=$((100 * (mem_total_kb - mem_available_kb) / mem_total_kb))
        (( memory_used_percent >= MEMORY_WARN_PERCENT )) && warn "内存已用 ${memory_used_percent}% 达到阈值 ${MEMORY_WARN_PERCENT}%"
    else mem_total_kb=null; mem_available_kb=null; warn "无法解析内存数据"; fi
elif [[ "$mem_total_kb" == null ]]; then warn "无法读取 $PROC_ROOT/meminfo"; fi

disk=$(df -P -x tmpfs -x devtmpfs 2>/dev/null | tail -n +2 || true)
inodes=$(df -Pi -x tmpfs -x devtmpfs 2>/dev/null | tail -n +2 || true)
[[ -n "$disk" ]] || disk=$(df -P 2>/dev/null | tail -n +2 || true)
[[ -n "$inodes" ]] || inodes=$(df -Pi 2>/dev/null | tail -n +2 || true)
[[ -n "$disk" ]] || warn "无法采集磁盘使用率"
[[ -n "$inodes" ]] || warn "无法采集 inode 使用率"
while read -r _ _ _ _ used mount; do [[ "$used" =~ ^[0-9]+%$ ]] && (( ${used%%%} >= DISK_WARN_PERCENT )) && warn "磁盘 $mount 使用率 $used 达到阈值"; done <<< "$disk"
while read -r _ _ _ _ used mount; do [[ "$used" =~ ^[0-9]+%$ ]] && (( ${used%%%} >= INODE_WARN_PERCENT )) && warn "inode $mount 使用率 $used 达到阈值"; done <<< "$inodes"
ports=''
if command -v ss >/dev/null 2>&1; then
    ports=$(ss -H -ltn 2>/dev/null | wc -l | tr -d '[:space:]') || { ports=''; warn "无法查询 TCP 监听数"; }
elif command -v lsof >/dev/null 2>&1; then
    # lsof can return non-zero when no visible matches; do not assume zero.
    ports=$(lsof -nP -iTCP -sTCP:LISTEN 2>/dev/null | awk 'NR>1 {count++} END {print count+0}') ||
        { ports=''; warn "无法确认 TCP 监听数"; }
else warn "缺少 ss/lsof，跳过监听端口统计"; fi
services=''
if command -v systemctl >/dev/null 2>&1; then
    services=$(systemctl --no-legend --no-pager --state=failed --type=service 2>/dev/null | wc -l | tr -d '[:space:]') ||
        { services=''; warn "无法查询 systemd 失败服务"; }
else warn "缺少 systemctl，跳过失败服务统计"; fi

# -k fixes the unit on GNU, BSD, and BusyBox df. Only collect numbers, not device names.
root_total=null; root_free=null; root_used=null
if root_line=$(LC_ALL=C df -Pk / 2>/dev/null | awk 'NR==2 {print $2, $4, $5}'); then
    read -r total free used <<< "$root_line"
    if [[ "$total" =~ ^[1-9][0-9]*$ && "$free" =~ ^(0|[1-9][0-9]*)$ && "$used" =~ ^(0|[1-9][0-9]*)%$ ]]; then
        root_total=$total; root_free=$free; root_used=${used%%%}
    fi
fi
[[ "$root_total" != null ]] || warn "无法读取根分区容量"

if [[ "$FORMAT" == json ]]; then
    printf '{"schema_version":1,"platform":"%s","captured_at":"%s","system_disk_kb":{"total":%s,"available":%s,"used_percent":%s},' "$platform" "$captured_at" "$root_total" "$root_free" "$root_used"
    printf '"uptime_seconds":%s,"load":{"1m":%s,"5m":%s,"15m":%s},"memory_kb":{"total":%s,"available":%s,"used_percent":%s},"listening_tcp_ports":%s,"failed_services":%s,"warnings":[' "$uptime_seconds" "$load1" "$load5" "$load15" "$mem_total_kb" "$mem_available_kb" "$memory_used_percent" "${ports:-null}" "${services:-null}"
    for i in "${!WARNINGS[@]}"; do (( i )) && printf ','; printf '"%s"' "$(json_escape "${WARNINGS[i]}")"; done
    printf ']}\n'
else
    st_info "只读系统健康快照"
    printf '运行时间（秒）: %s\n负载（1/5/15m）: %s / %s / %s\n内存（KiB，总计/可用/已用）: %s / %s / %s%%\n监听 TCP 端口: %s\n失败 systemd 服务: %s\n' "$uptime_seconds" "$load1" "$load5" "$load15" "$mem_total_kb" "$mem_available_kb" "$memory_used_percent" "${ports:-"未知"}" "${services:-"未知"}"
    printf '\n磁盘使用率:\n%s\n\nInode 使用率:\n%s\n' "${disk:-"未知"}" "${inodes:-"未知"}"
fi
if [[ "$STRICT" == true && ${#WARNINGS[@]} -gt 0 ]]; then
    exit 1
fi
exit 0
