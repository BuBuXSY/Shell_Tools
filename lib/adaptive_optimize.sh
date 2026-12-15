#!/usr/bin/env bash
# 🧭 ShellBento：本机自适应优化。默认只读；写入、验证和撤销均限所选项目。
set -uo pipefail

OPT_CONFIG=/etc/config/sqm
OPT_STATE=''
OPT_SQM_INIT=/etc/init.d/sqm
OPT_PROFILE_STATE=''

opt_err() { printf '%s\n' "⚠️  $*" >&2; }
opt_has() { command -v "$1" >/dev/null 2>&1; }
opt_root() { [[ "$EUID" -eq 0 ]]; }
opt_is_openwrt() {
    [[ "$(uname -s)" == Linux ]] &&
        { [[ -f /etc/openwrt_release ]] || grep -Eq '^ID=("openwrt"|openwrt)$' /etc/os-release 2>/dev/null; }
}
opt_is_mac() { [[ "$(uname -s)" == Darwin ]]; }
opt_is_linux() {
    [[ "$(uname -s)" == Linux ]] && ! opt_is_openwrt || return 1
    case "$(uname -r)" in *[Mm]icrosoft*|*[Ww][Ss][Ll]*) return 1;; esac
    if [[ -e /.dockerenv || -e /run/.containerenv ]]; then return 1; fi
    if opt_has systemd-detect-virt && systemd-detect-virt --container --quiet; then return 1; fi
    return 0
}
opt_usage() {
    cat <<'USAGE'
🧭 ShellBento · 自适应优化（默认只读）
  ./shell_tools.sh --optimize
  ./shell_tools.sh --optimize --sqm NAME --download-kbps N --upload-kbps N [--apply]
  ./shell_tools.sh --optimize --tuned PROFILE [--apply]
  ./shell_tools.sh --optimize --finder-pathbar [--apply]
  ./shell_tools.sh --optimize --restore BACKUP_DIR [--apply]
Windows 原生：PowerShell 中运行 .\optimize_windows.ps1。
--apply 只修改选中的项目；必须在终端里输入 APPLY 确认。不会安装依赖或更改防火墙。
USAGE
}

opt_number() { [[ "$1" =~ ^[1-9][0-9]{0,6}$ ]] && (( 10#$1 <= 10000000 )); }

opt_confirm() {
    local answer
    [[ -t 0 && -t 1 ]] || { opt_err '变更需要交互终端。'; return 1; }
    read -r -p '确认执行这一项？请输入 APPLY：' answer || return 1
    [[ "$answer" == APPLY ]] || { opt_err '已取消，未修改。'; return 1; }
}

opt_baseline() {
    local platform=$1 cpu='' ram='' disk='' battery='' virt='' wan='' sw='' hw='' out=''
    # Keep substitution syntax ASCII even when the translated fallback is UTF-8.
    local unknown='未知' offload_unknown='未显式配置/未知' no_recommendation='无可靠建议'
    printf '🧭 ShellBento · 自适应优化 | 平台：%s\n' "$platform"
    case "$platform" in
        macos)
            cpu=$(sysctl -n hw.logicalcpu 2>/dev/null || true)
            ram=$(sysctl -n hw.memsize 2>/dev/null | awk '/^[0-9]+$/ {printf "%.1f", $1 / 1073741824}' || true)
            battery=$(LC_ALL=C pmset -g batt 2>/dev/null | awk 'NR==1 {print}' || true)
            ;;
        linux|openwrt|wsl)
            cpu=$(getconf _NPROCESSORS_ONLN 2>/dev/null || true)
            if [[ ! "$cpu" =~ ^[1-9][0-9]*$ ]]; then
                cpu=$(awk '/^processor[[:space:]]*:/{n++} END {if(n) print n}' /proc/cpuinfo 2>/dev/null || true)
            fi
            ram=$(awk '/^MemTotal:/ {printf "%.1f", $2 / 1048576}' /proc/meminfo 2>/dev/null || true)
            ;;
        windows|unknown)
            printf '%s\n' '🪟 Windows 原生用 PowerShell 运行 optimize_windows.ps1；未知系统不自动调优。'
            return 0 ;;
    esac
    disk=$(LC_ALL=C df -P / 2>/dev/null | awk 'END {print $5}' || true)
    printf '🧠 逻辑 CPU：%s · 💾 内存：%s GiB · 💽 根目录已用：%s\n' "${cpu:-$unknown}" "${ram:-$unknown}" "${disk:-$unknown}"
    if [[ "$disk" =~ ^([0-9]{1,3})%$ ]] && (( 10#${BASH_REMATCH[1]} >= 85 )); then
        printf '%s\n' '📦 磁盘偏紧：先运行磁盘占用分析，不自动删文件。'
    fi
    case "$platform" in
        openwrt)
            if opt_has ubus && opt_has jsonfilter; then
                wan=$(ubus call network.interface.wan status 2>/dev/null | jsonfilter -e '@.l3_device' 2>/dev/null || true)
            fi
            if opt_has uci; then
                sw=$(uci -q get firewall.@defaults\[0\].flow_offloading 2>/dev/null || true)
                hw=$(uci -q get firewall.@defaults\[0\].flow_offloading_hw 2>/dev/null || true)
            fi
            printf '📡 WAN 设备：%s · 软件卸载：%s · 硬件卸载：%s\n' "${wan:-$unknown}" "${sw:-$offload_unknown}" "${hw:-$offload_unknown}"
            if [[ "$hw" == 1 || "$sw" == 1 ]]; then
                printf '%s\n' '⚠️  已启用流量卸载，先确认队列没有被绕过；本工具不会自动关闭卸载。'
            fi
            if [[ -r "$OPT_CONFIG" ]] && opt_has uci; then
                printf '%s\n' '🎛️  已登记的 SQM 队列（不含配置密钥）：'
                out=$(uci -q show sqm 2>/dev/null || true)
                printf '%s\n' "$out" | awk -F= '$2=="queue" && ($1 ~ /^sqm\.[a-zA-Z0-9_]+$/ || $1 ~ /^sqm\.@queue\[[0-9]+\]$/) {print $1}'
            else
                printf '%s\n' '🎛️  未检测到 SQM 配置；先量空闲和满载延迟，再决定是否引入 SQM。'
            fi
            printf '%s\n' '📏 下载/上传值以有线实测为准；不猜带宽、不自动测速。'
            ;;
        linux)
            if opt_has systemd-detect-virt; then virt=$(systemd-detect-virt 2>/dev/null || true); fi
            printf '🧩 虚拟化：%s\n' "${virt:-$unknown}"
            if opt_has tuned-adm; then
                out=$(opt_tuned_recommend || true)
                printf '🎛️  TuneD 当前：%s · 建议：%s\n' "$(opt_tuned_current || printf '%s' "$unknown")" "${out:-$no_recommendation}"
            else
                printf '%s\n' '🎛️  未安装 TuneD；不会叠加 sysctl、改 CPU governor 或强制安装依赖。'
            fi
            ;;
        macos)
            printf '🔋 电源：%s\n' "${battery:-$unknown}"
            printf '📂 Finder 路径栏：%s；可调整此用户的使用偏好，不宣称提高跑分。'$'\n' "$(opt_finder_current || printf '%s' "$unknown")"
            printf '%s\n' '🧩 不重启 Finder，不改系统安全、交换空间或访问权限。'
            ;;
        wsl) printf '%s\n' '🪟 WSL 仅提供来宾基线；系统电源与日常桌面配置请在 Windows 原生入口调整。' ;;
    esac
}

opt_state_dir() {
    local dir=$1
    [[ ! -L "$dir" && ( ! -e "$dir" || -d "$dir" ) ]] || return 1
    (umask 077; mkdir -p -- "$dir")
}

opt_new_backup() {
    opt_state_dir "$1" || return 1
    (umask 077; mktemp -d "$1/$2.XXXXXX")
}

opt_valid_backup() {
    local root=$1 prefix=$2 dir=$3 f
    [[ -d "$dir" && ! -L "$dir" && "${dir%/*}" == "$root" &&
        "${dir##*/}" =~ ^${prefix}\.[A-Za-z0-9]+$ ]] || return 1
    for f in before after; do
        [[ -f "$dir/$f" && ! -L "$dir/$f" && -O "$dir/$f" ]] || return 1
    done
}

opt_sqm_get() { uci -q get "sqm.$1" 2>/dev/null; }

opt_sqm_clean() {
    local changes
    changes=$(uci -q changes sqm 2>/dev/null) || return 1
    [[ -z "$changes" ]]
}

opt_sqm_validate() {
    local name=$1 show active_count
    [[ "$name" =~ ^[A-Za-z0-9_]{1,64}$ ]] || { opt_err '需提供一个已启用的具名 SQM 队列。'; return 1; }
    [[ -f "$OPT_CONFIG" && ! -L "$OPT_CONFIG" ]] && opt_has uci || { opt_err '未发现可读的本机 SQM 配置。'; return 1; }
    [[ "$(opt_sqm_get "$name")" == queue && "$(opt_sqm_get "$name.enabled")" == 1 ]] || {
        opt_err '只调已有且启用的队列，不新建队列或自动开 SQM。'; return 1;
    }
    show=$(uci -q show sqm 2>/dev/null) || return 1
    active_count=$(printf '%s\n' "$show" | awk -F= '$1 ~ /^sqm\.[^.]+\.enabled$/ {gsub(/\047|"/,"",$2); if($2=="1") n++} END {print n+0}')
    [[ "$active_count" == 1 ]] || { opt_err '有多个启用的 SQM 队列，拒绝整组重载。'; return 1; }
    OPT_IFACE=$(opt_sqm_get "$name.interface") || return 1
    OPT_QDISC=$(opt_sqm_get "$name.qdisc") || return 1
    [[ "$OPT_IFACE" =~ ^[A-Za-z0-9_][A-Za-z0-9_.:-]*$ ]] || return 1
    [[ "$OPT_QDISC" == cake || "$OPT_QDISC" == fq_codel ]] || { opt_err '仅支持已使用 CAKE 或 fq_codel 的队列。'; return 1; }
    OPT_DOWN=$(opt_sqm_get "$name.download") || return 1
    OPT_UP=$(opt_sqm_get "$name.upload") || return 1
    [[ "$OPT_DOWN" =~ ^[0-9]+$ && "$OPT_UP" =~ ^[0-9]+$ ]]
}

opt_sqm_ready() {
    opt_is_openwrt && opt_root || { opt_err '仅在 OpenWrt 本机以管理员身份执行。'; return 1; }
    [[ -x "$OPT_SQM_INIT" ]] || { opt_err '找不到可执行的 SQM 服务脚本。'; return 1; }
    opt_has tc || { opt_err '缺少 tc，无法验证实时队列。'; return 1; }
    opt_sqm_clean || { opt_err 'SQM 存在未提交的变更，或无法确认配置干净。'; return 1; }
    if [[ "$(uci -q get firewall.@defaults\[0\].flow_offloading_hw 2>/dev/null || true)" == 1 ||
          "$(uci -q get firewall.@defaults\[0\].flow_offloading 2>/dev/null || true)" == 1 ]]; then
        opt_err '检测到流量卸载；保持路由配置不变，请先确认卸载与整形兼容。'
        return 1
    fi
}

opt_sqm_live() {
    tc qdisc show dev "$OPT_IFACE" 2>/dev/null | grep -Eq "^qdisc ${OPT_QDISC} [^ ]+ root([[:space:]]|$)"
}

opt_sqm_restart() {
    "$OPT_SQM_INIT" restart >/dev/null 2>&1
}

opt_replace_config() {
    local src=$1 expected=$2 tmp
    [[ ! -L "$OPT_CONFIG" ]] && cmp -s "$expected" "$OPT_CONFIG" && opt_sqm_clean || return 1
    tmp=$(mktemp "${OPT_CONFIG}.shellbento.XXXXXX") || return 1
    if ! cp -p -- "$src" "$tmp" || ! mv -f -- "$tmp" "$OPT_CONFIG"; then
        rm -f -- "$tmp"; return 1
    fi
}

opt_sqm_apply() (
    local name=$1 down=$2 up=$3 backup stage lock
    opt_sqm_validate "$name" && opt_sqm_ready && opt_sqm_live || { opt_err '当前没有可验证的 SQM 基线，未改限速。'; return 1; }
    if [[ "$OPT_DOWN" == "$down" && "$OPT_UP" == "$up" ]]; then
        printf '%s\n' '✅ 目标速率已经生效，无需重载。'
        return 0
    fi
    opt_confirm || return 1
    opt_state_dir "$OPT_STATE" || return 1
    lock="$OPT_STATE/sqm.lock"
    mkdir -- "$lock" 2>/dev/null || { opt_err '另有 ShellBento SQM 操作，或上次未正常结束。'; return 1; }
    trap 'rmdir -- "$lock" 2>/dev/null || true' EXIT
    opt_sqm_validate "$name" && opt_sqm_ready && opt_sqm_live || return 1
    backup=$(opt_new_backup "$OPT_STATE" sqm) || return 1
    stage="$backup/stage"
    mkdir -- "$stage" "$stage/delta" || return 1
    cp -p -- "$OPT_CONFIG" "$backup/before" &&
        cp -p -- "$backup/before" "$stage/sqm" || return 1
    printf '%s\n' "$name" > "$backup/queue" || return 1
    uci -c "$stage" -P "$stage/delta" set "sqm.$name.download=$down" &&
        uci -c "$stage" -P "$stage/delta" set "sqm.$name.upload=$up" &&
        uci -c "$stage" -P "$stage/delta" commit sqm &&
        cp -p -- "$stage/sqm" "$backup/after" || { opt_err '生成新配置失败，未修改。'; return 1; }
    opt_replace_config "$backup/after" "$backup/before" || { opt_err '配置被并发修改或发布失败，未重载。'; return 1; }
    if opt_sqm_restart && opt_sqm_live &&
        [[ "$(opt_sqm_get "$name.download")" == "$down" && "$(opt_sqm_get "$name.upload")" == "$up" ]]; then
        printf '✅ SQM 已重载，接口队列和配置速率已核对。备份：%s\n' "$backup"
        printf '📏 请在同一有线客户端回测满载延迟；需要撤销：--optimize --restore %q --apply\n' "$backup"
    else
        if opt_replace_config "$backup/before" "$backup/after" && opt_sqm_restart && opt_sqm_live; then
            opt_err "应用验证未通过，已恢复原 SQM 配置。备份：$backup"
        else
            opt_err "应用验证未通过，无法确认已恢复；请通过局域网或控制台检查。备份：$backup"
        fi
        return 1
    fi
)

opt_sqm_restore() (
    local backup=$1 name lock
    opt_valid_backup "$OPT_STATE" sqm "$backup" && [[ -O "$backup/queue" && ! -L "$backup/queue" ]] || return 1
    IFS= read -r name < "$backup/queue" || return 1
    opt_sqm_validate "$name" && opt_sqm_ready && opt_sqm_live || return 1
    opt_confirm || return 1
    lock="$OPT_STATE/sqm.lock"
    mkdir -- "$lock" 2>/dev/null || { opt_err '另有 SQM 操作，未撤销。'; return 1; }
    trap 'rmdir -- "$lock" 2>/dev/null || true' EXIT
    opt_replace_config "$backup/before" "$backup/after" || { opt_err 'SQM 已被其他操作修改，拒绝覆盖。'; return 1; }
    if ! opt_sqm_restart || ! opt_sqm_live; then
        if opt_replace_config "$backup/after" "$backup/before" && opt_sqm_restart && opt_sqm_live; then
            opt_err "撤销后的队列未就绪，已恢复到撤销前。备份：$backup"
        else
            opt_err "撤销验证未通过，无法确认当前队列；请检查路由器。备份：$backup"
        fi
        return 1
    fi
    printf '%s\n' '✅ 已恢复 SQM 的旧配置和接口队列。'
)

opt_tuned_current() {
    local s value
    s=$(LC_ALL=C tuned-adm active 2>/dev/null) || return 1
    value=$(printf '%s\n' "$s" | sed -n 's/^Current active profile: //p')
    [[ "$value" =~ ^[a-zA-Z0-9_-]+$ ]] || return 1
    printf '%s\n' "$value"
}
opt_tuned_recommend() {
    local value
    value=$(LC_ALL=C tuned-adm recommend 2>/dev/null) || return 1
    [[ "$value" =~ ^[a-zA-Z0-9_-]+$ ]] || return 1
    printf '%s\n' "$value"
}
opt_tuned_set() {
    tuned-adm profile "$1" >/dev/null 2>&1 &&
        [[ "$(opt_tuned_current)" == "$1" ]] &&
        LC_ALL=C tuned-adm verify >/dev/null 2>&1
}
opt_tuned_apply() {
    local wanted=$1 previous recommendation backup
    opt_is_linux && opt_root && opt_has tuned-adm || { opt_err '需要真 Linux、已运行的 TuneD 和管理员权限。'; return 1; }
    previous=$(opt_tuned_current) || { opt_err '未识别到当前生效的 TuneD 配置，不自动启用服务。'; return 1; }
    recommendation=$(opt_tuned_recommend || true)
    case "$wanted" in
        balanced) ;;
        virtual-guest|powersave|throughput-performance|latency-performance)
            [[ "$wanted" == "$recommendation" ]] || { opt_err '该配置不是本机 TuneD 推荐项。'; return 1; };;
        *) opt_err '仅支持 balanced 或受支持的本机推荐项。'; return 1;;
    esac
    if [[ "$previous" == "$wanted" ]]; then printf '%s\n' '✅ TuneD 已在使用该配置。'; return 0; fi
    printf '🎛️  TuneD：%s → %s；会改系统运行设置，适合维护窗口。'$'\n' "$previous" "$wanted"
    opt_confirm || return 1
    backup=$(opt_new_backup "$OPT_STATE" tuned) || return 1
    printf '%s\n' "$previous" > "$backup/before" && printf '%s\n' "$wanted" > "$backup/after" || return 1
    [[ "$(opt_tuned_current)" == "$previous" ]] || { opt_err '配置已并发变更。'; return 1; }
    if opt_tuned_set "$wanted"; then printf '✅ TuneD 已验证。备份：%s\n' "$backup"
    else
        if opt_tuned_set "$previous"; then opt_err '配置验证失败，已恢复原配置。'
        else opt_err "配置验证失败且未确认恢复，请检查 TuneD。备份：$backup"; fi
        return 1
    fi
}

opt_finder_current() {
    local value kind msg
    if ! kind=$(LC_ALL=C defaults read-type com.apple.finder ShowPathbar 2>&1); then
        msg=$kind
        case "$msg" in *"does not exist"*) printf 'unset\n'; return 0;; *) return 1;; esac
    fi
    [[ "$kind" == 'Type is boolean' ]] || return 1
    value=$(defaults read com.apple.finder ShowPathbar 2>/dev/null) || return 1
    case "$value" in 0|1) printf '%s\n' "$value";; *) return 1;; esac
}
opt_finder_set() {
    case "$1" in
        unset) defaults delete com.apple.finder ShowPathbar >/dev/null 2>&1 || return 1 ;;
        0) defaults write com.apple.finder ShowPathbar -bool false || return 1 ;;
        1) defaults write com.apple.finder ShowPathbar -bool true || return 1 ;;
        *) return 1 ;;
    esac
    [[ "$(opt_finder_current)" == "$1" ]]
}
opt_finder_apply() {
    local previous backup
    if ! opt_is_mac || opt_root; then opt_err '用当前 macOS 桌面账号执行，不能用 sudo。'; return 1; fi
    previous=$(opt_finder_current) || { opt_err 'Finder 路径栏现有值不可验证。'; return 1; }
    if [[ "$previous" == 1 ]]; then printf '%s\n' '✅ Finder 路径栏已开启。'; return 0; fi
    opt_confirm || return 1
    backup=$(opt_new_backup "$OPT_PROFILE_STATE" finder) || return 1
    printf '%s\n' "$previous" > "$backup/before" && printf '1\n' > "$backup/after" || return 1
    [[ "$(opt_finder_current)" == "$previous" ]] || return 1
    if opt_finder_set 1; then
        printf '✅ Finder 路径栏偏好已保存。无需强制重启 Finder。备份：%s\n' "$backup"
    else
        if [[ "$(opt_finder_current)" == 1 ]]; then opt_finder_set "$previous" || true; fi
        opt_err "无法验证 Finder 变更。备份：$backup"; return 1
    fi
}

opt_restore() {
    local backup=$1 before after kind root
    case "${backup##*/}" in
        sqm.*) opt_sqm_restore "$backup"; return ;;
        tuned.*)
            opt_is_linux && opt_root || return 1
            kind=tuned; root=$OPT_STATE ;;
        finder.*)
            if ! opt_is_mac || opt_root; then return 1; fi
            kind=finder; root=$OPT_PROFILE_STATE ;;
        *) opt_err '不是受支持的 ShellBento 备份目录。'; return 1 ;;
    esac
    opt_valid_backup "$root" "$kind" "$backup" || return 1
    IFS= read -r before < "$backup/before" && IFS= read -r after < "$backup/after" || return 1
    if [[ "$kind" == tuned ]]; then
        [[ "$before" =~ ^[A-Za-z0-9_-]+$ && "$after" =~ ^[A-Za-z0-9_-]+$ ]] || return 1
        opt_confirm || return 1
        [[ "$(opt_tuned_current)" == "$after" ]] || { opt_err 'TuneD 已有较新修改，拒绝覆盖。'; return 1; }
        if ! opt_tuned_set "$before"; then
            opt_tuned_set "$after" || true
            opt_err '无法验证撤销，请检查当前 TuneD 配置。'; return 1
        fi
    else
        case "$before:$after" in unset:1|0:1) ;; *) return 1 ;; esac
        opt_confirm || return 1
        [[ "$(opt_finder_current)" == "$after" ]] || { opt_err 'Finder 偏好已修改，拒绝覆盖。'; return 1; }
        opt_finder_set "$before" || return 1
    fi
    printf '%s\n' '✅ 已撤销此项优化。'
}

optimize_main() {
    local platform=${1:-unknown} apply=0 action='' section='' down='' up='' profile='' backup=''
    OPT_STATE=/root/.shellbento-optimize
    OPT_PROFILE_STATE="$HOME/.shellbento-optimize"
    if (( $# )); then shift; fi
    while (( $# )); do
        case "$1" in
            --help|-h) opt_usage; return 0 ;;
            --apply) apply=1 ;;
            --sqm|--tuned|--restore)
                [[ $# -ge 2 && -z "$action" ]] || { opt_usage >&2; return 2; }
                case "$1" in --sqm) action=sqm; section=$2;; --tuned) action=tuned; profile=$2;; --restore) action=restore; backup=$2;; esac
                shift ;;
            --download-kbps|--upload-kbps)
                [[ $# -ge 2 ]] || { opt_usage >&2; return 2; }
                if [[ "$1" == --download-kbps ]]; then down=$2; else up=$2; fi
                shift ;;
            --finder-pathbar) [[ -z "$action" ]] || return 2; action=finder ;;
            *) opt_err "未知参数：$1"; return 2 ;;
        esac
        shift
    done
    if [[ -n "$down$up" && "$action" != sqm ]]; then opt_err '速率参数只能与 --sqm 搭配。'; return 2; fi
    if [[ -z "$action" && "$apply" -eq 1 ]]; then opt_err '--apply 必须明确选择一项。'; return 2; fi
    opt_baseline "$platform"
    case "$action" in
        '') return 0 ;;
        sqm)
            [[ "$platform" == openwrt ]] && opt_number "$down" && opt_number "$up" || {
                opt_err '仅 OpenWrt；需要明确提供 1–10000000 kbit/s 的下载和上传值。'; return 2;
            }
            opt_sqm_validate "$section" || return 1
            printf '👀 SQM %s (%s)：下载 %s → %s、上传 %s → %s kbit/s。'$'\n' "$section" "$OPT_IFACE" "$OPT_DOWN" "$down" "$OPT_UP" "$up"
            if (( apply )); then opt_sqm_apply "$section" "$down" "$up"; return; fi
            opt_sqm_ready || { opt_err '仅预览，未修改设置。'; return 1; }
            opt_sqm_live || { opt_err '接口上未发现预期的 SQM 根队列；未修改设置。'; return 1; }
            printf '%s\n' '✅ 当前具备 SQM 调整条件。执行前仍会重新核对。' ;;
        tuned)
            [[ "$platform" == linux && "$profile" =~ ^[A-Za-z0-9_-]+$ ]] || return 2
            printf '👀 TuneD 计划：%s（应用时重新验证硬件建议）。'$'\n' "$profile"
            if (( apply )); then opt_tuned_apply "$profile"; return; fi ;;
        finder)
            [[ "$platform" == macos ]] || return 2
            printf '%s\n' '👀 仅开启 Finder 路径栏，可撤销。'
            if (( apply )); then opt_finder_apply; return; fi ;;
        restore)
            printf '👀 待核对的备份：%s。若当前设置已被其他程序改过，将拒绝覆盖。'$'\n' "$backup"
            if (( apply )); then opt_restore "$backup"; return; fi ;;
    esac
    printf '%s\n' '👀 仅预览，未修改设置。'
}
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then optimize_main "$@"; fi
