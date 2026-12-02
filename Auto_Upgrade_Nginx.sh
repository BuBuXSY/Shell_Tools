#!/bin/bash
# ====================================================
# MIT License
#
# Copyright (c) 2025 BuBuXSY
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.
# ====================================================
# 🌉 Nginx 编译安装脚本 v3.1
# 支持最新主线版本 / 稳定版本
# By: BuBuXSY
# Version: 2026-12-02 (v3.1)
#
# v3.0 变更摘要（相对 v2.1）
#   1. 依赖版本升级：OpenSSL 3.5.7 -> 4.1.1（可 --openssl lts 回落 3.5.10）、
#      PCRE2 10.47 -> 10.49、zlib 1.3.1 -> 1.4、ngx_brotli 跟随上游 2026-10。
#   2. 新增静态模块：ngx_devel_kit、headers-more、set-misc、ngx_cache_purge、
#      可选 njs（--njs）。中文字面收益见 README 段。
#   3. 新增 --with-http_degradation_module：可配置 sbrk 阈值，触发后返回 204 或关闭连接（444）。
#   4. 移除 --with-mail/mail_ssl：本机配置无 mail 段，属于白送的攻击面。
#   5. OpenSSL 版本可命令行指定（--openssl 4.1.1|3.5.10|...），自选版本的 commit 由 tag 现查，
#      不再依赖手写死 commit 值。
#   6. 构建清单落盘（/var/backups/nginx/manifest_*.txt），解决“/var/tmp 被清后
#      无法重现构建”的问题。
#   7. 编译后可移植性开关：NGINX_MARCH=native(默认)|x86-64-v2|v3|v4。
#      默认 native 会把二进制绑死在当前 CPU 型号上，迁移机器会 illegal instruction。
#   8. 安装后强制断言：实际运行的二进制里的 OpenSSL 版本与模块清单必须与预期一致，
#      不一致直接判失败（避免“装了个看起来成功但没生效的包”）。
#
# v3.1 变更摘要（相对 v3.0）
#   1. njs 改为默认编入（--no-njs 可关）。
#   2. 砍掉无用的模块与指令：mail/mail_ssl、http_flv、http_mp4、
#      http_autoindex、http_userid —— 只减攻击面与体积，不影响现有站点。
#   3. 指令集改为「按硬件自动选可移植基线」：x86_64 按 CPU 实测能力落到
#      x86-64-v2/v3/v4，aarch64 用发行版默认基线，不再默认 -march=native。
#      native 仍可用 NGINX_MARCH=native 显式打开。
#      这样二进制不会绑死当前 CPU 型号，换同指令集级别的机器仍能跑。
#   4. 编译目录仍是“编完即清”，另外新增启动时收割历史残留（默认 2 天前的
#      nginx-build.*），并配套 cron 清理脚本 nginx_build_gc.sh。
# ====================================================

set -uo pipefail
# 注意：去掉 -e，改为每步手动处理，避免单步失败终止整个流程

[[ "${DEBUG:-0}" == "1" ]] && set -x

# =========================
# 🎨 颜色定义（兼容 bash 3.x，不用关联数组）
# =========================
C_GREEN="\e[1;32m"; C_RED="\e[1;31m"; C_YELLOW="\e[1;33m"
C_BLUE="\e[1;34m"; C_CYAN="\e[1;36m"; C_RESET="\e[0m"

# =========================
# 📋 全局变量
# =========================
LOG_FILE="/var/log/nginx_install_$(date +%Y%m%d_%H%M%S).log"
BUILD_DIR=""
BACKUP_DIR="/var/backups/nginx"
NGINX_USER="nginx"
NGINX_GROUP="nginx"
CPU_CORES=$(nproc 2>/dev/null || echo 1)
KTLS_SUPPORTED=0                       # 默认关闭，preflight 中按内核版本覆盖
VERSION_CHANNEL=""
ASSUME_YES=0
PLAN_ONLY=0
WITH_NJS=1
LAST_BINARY_BACKUP=""
LAST_NGINX_CONF_BACKUP=""
LAST_SYSTEMD_UNIT_BACKUP=""
SYSTEMD_UNIT_PATH=""
NGINX_ENABLE_STATE=""
BINARY_WAS_PRESENT=0
NGINX_CONF_WAS_PRESENT=0
SYSTEMD_UNIT_WAS_PRESENT=0
NGINX_WAS_ACTIVE=0
INSTALL_PENDING=0
SERVICE_RESTART_ATTEMPTED=0
SYSTEMD_UNIT_WRITE_ATTEMPTED=0
LOG_READY=0
RUN_STARTED=0
NETWORK_PROXY=""
MANIFEST_FILE=""

# =========================
# 🔐 版本与固定提交
# 发布包固定 SHA-256，Git 源码固定完整 commit。
# annotated tag 必须使用解引用后的 commit。
# =========================
# OpenSSL：默认跟最新 feature 分支；LTS 见 OPENSSL_LTS_*
OPENSSL_LATEST_VERSION="4.1.1"
OPENSSL_LATEST_SHA256="cb6a1080edd2f71fd0cf785d57df479fe67998aa166151f407cb50e50db8fc62"
OPENSSL_VERSION="$OPENSSL_LATEST_VERSION"
OPENSSL_SHA256="$OPENSSL_LATEST_SHA256"
OPENSSL_COMMIT=""
OPENSSL_LTS_VERSION="3.5.10"
OPENSSL_LTS_SHA256="809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03"

PCRE2_VERSION="10.49"
PCRE2_SHA256="929f0b20e62879252a15886b06c89f1edef61a363cbd5826fb041080a5e557ae"
ZLIB_VERSION="1.4"
ZLIB_SHA256="02dd159783677a749c04adbdd02b55b8a2bcc7e054f51b76b549199a916ad584"

NGX_BROTLI_COMMIT="53e0fb55f250f48fe80c0ddbf6c0f7103cdbaae1"
NGX_GEOIP2_COMMIT="445df24ef3781e488cee3dfe8a1e111997fc1dfe"
NGX_NDK_COMMIT="bd44d16302273052d6005d7bdb55f74e23813de3"
NGX_HEADERS_MORE_COMMIT="e30b10e0bb1cfb042d76ba3a865410ff95d65660"
NGX_SET_MISC_COMMIT="4a4e2ce09ac8a6505a58ef8a2265ff42a87a0c9d"
NGX_CACHE_PURGE_COMMIT="ccb36098b0570b7c30d9be2d22c26ee3440ca304" # nginx-modules 4.0.2
NJS_TAG="1.0.2"
NJS_COMMIT="72e6a980b9bf2a28ae2d568bbc3b6830a5d7c39e"

# 编译目标指令集：native 最快但不可迁移；要跨机器部署请设 NGINX_MARCH=x86-64-v3
NGINX_MARCH="${NGINX_MARCH:-auto}"

# OpenSSL 4.x 已从 TLS group 列表中移除的曲线。命中即说明现有 nginx.conf 的
# ssl_ecdh_curve 在新二进制下会直接 emerg: SSL_CTX_set1_curves_list(...) failed。
OPENSSL4_REMOVED_CURVES="secp256k1 secp192k1 secp224k1 sect163k1 sect163r1 sect163r2 \
sect193r1 sect193r2 sect233k1 sect233r1 sect239k1 sect283k1 sect283r1 sect409k1 \
sect409r1 sect571k1 sect571r1 brainpoolP256r1 brainpoolP384r1 brainpoolP512r1"

# =========================
# 📖 参数说明
# =========================
usage() {
    cat <<EOF
用法: $0 [--channel mainline|stable] [--openssl <版本>] [--njs] [--plan] [--yes] [--help]

  --channel  直接选择主线版或稳定版，省略时交互选择
  --openssl  OpenSSL 版本：latest(4.1.1) | lts(3.5.10) | 任意 tag 号（默认 latest）
  --njs      静态编译 njs（默认已开启，加此项无副作用）
  --no-njs   不编译 njs
  --yes      跳过安装确认（适合自动化执行）
  --plan     只显示当前版本、目标通道和变更范围
  --help     显示帮助

环境变量:
  NGINX_MARCH=auto|native|x86-64-v2|x86-64-v3|x86-64-v4     编译指令集（默认 auto：按 CPU 实测能力
                                              落到可移植的 x86-64-vN 基线）
  NGINX_BUILD_ROOT=/path                             编译临时目录（默认 /var/tmp）
  DEBUG=1                                            保留编译目录并输出追踪
EOF
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --channel)
                [[ $# -ge 2 ]] || { echo "❌ --channel 缺少参数" >&2; exit 2; }
                case "$2" in
                    mainline|stable) VERSION_CHANNEL="$2" ;;
                    *) echo "❌ 无效版本通道: $2（仅支持 mainline/stable）" >&2; exit 2 ;;
                esac
                shift 2
                ;;
            --openssl)
                [[ $# -ge 2 ]] || { echo "❌ --openssl 缺少参数" >&2; exit 2; }
                resolve_openssl_target "$2" || exit 2
                shift 2
                ;;
            --njs) WITH_NJS=1; shift ;;
            --no-njs) WITH_NJS=0; shift ;;
            --yes|-y) ASSUME_YES=1; shift ;;
            --plan|--dry-run) PLAN_ONLY=1; shift ;;
            --help|-h) usage; exit 0 ;;
            *) echo "❌ 未知参数: $1" >&2; usage >&2; exit 2 ;;
        esac
    done
}

# 把 --openssl 的入参解析成 (版本, commit) 二元组。
# latest/lts 走固定发布包；其他版本号现场查 tag 对应的 commit。
resolve_openssl_target() {
    local want=$1
    case "$want" in
        latest|"$OPENSSL_LATEST_VERSION")
            OPENSSL_VERSION="$OPENSSL_LATEST_VERSION"
            OPENSSL_SHA256="$OPENSSL_LATEST_SHA256"
            OPENSSL_COMMIT=""
            return 0 ;;
        lts|3.5|"$OPENSSL_LTS_VERSION")
            OPENSSL_VERSION="$OPENSSL_LTS_VERSION"
            OPENSSL_SHA256="$OPENSSL_LTS_SHA256"
            OPENSSL_COMMIT=""
            return 0 ;;
    esac
    [[ "$want" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
        || { echo "❌ --openssl 需要 latest|lts|X.Y.Z，收到: $want" >&2; return 1; }
    local sha
    sha=$(resolve_tag_commit "https://github.com/openssl/openssl.git" "openssl-${want}")
    if [[ ! "$sha" =~ ^[0-9a-f]{40}$ ]]; then
        echo "❌ 查不到 OpenSSL $want 的 tag commit（版本号不存在或网络不可用）" >&2
        return 1
    fi
    OPENSSL_SHA256=""
    OPENSSL_VERSION="$want"
    OPENSSL_COMMIT="$sha"
    return 0
}

# Keep every external request on the same path.  curl, wget and git each have
# slightly different environment handling; the script uses curl for HTTP and
# passes this value explicitly to git.
configure_network_proxy() {
    local configured_proxy="${HTTPS_PROXY:-${https_proxy:-${HTTP_PROXY:-${http_proxy:-${ALL_PROXY:-${all_proxy:-}}}}}}"
    if [[ -n "$configured_proxy" ]]; then
        NETWORK_PROXY="$configured_proxy"
        export HTTP_PROXY="$configured_proxy" HTTPS_PROXY="$configured_proxy"
        export http_proxy="$configured_proxy" https_proxy="$configured_proxy"
        # All URLs used by this installer are public release endpoints.  A
        # stale NO_PROXY entry must not silently bypass the selected proxy.
        export NO_PROXY="" no_proxy=""
        print_msg INFO "检测到代理，将所有外部下载统一经由: $configured_proxy"
    else
        NETWORK_PROXY=""
        print_msg INFO "未检测到代理，外部下载使用系统直连"
    fi
}

# =========================
# 📋 日志系统
# =========================
print_msg() {
    local level=$1 msg=$2 color emoji
    case $level in
        INFO)    color=$C_BLUE;   emoji="ℹ️ " ;;
        SUCCESS) color=$C_GREEN;  emoji="✅" ;;
        ERROR)   color=$C_RED;    emoji="❌" ;;
        WARN)    color=$C_YELLOW; emoji="⚠️ " ;;
        STEP)    color=$C_CYAN;   emoji="🔧" ;;  # 新增：标记主要步骤
        *)       color=$C_RESET;  emoji="  " ;;
    esac
    local line
    line="$(date '+%H:%M:%S') ${emoji} ${msg}"
    if [[ "$LOG_READY" -eq 1 ]]; then
        echo -e "${color}${line}${C_RESET}" | tee -a "$LOG_FILE"
    else
        echo -e "${color}${line}${C_RESET}"
    fi
}

# 带分隔线的步骤标题，视觉更清晰
print_step() {
    echo -e "\n${C_CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${C_RESET}"
    print_msg STEP "$1"
    echo -e "${C_CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${C_RESET}"
}

# =========================
# 🛡 前置检查
# =========================
# OpenSSL 4.x 兼容性预检：4.x 把一批老曲线从 TLS group 列表里删掉了，
# 若 nginx.conf 仍写着它们，新二进制会直接 emerg 起不来（编译 5 分钟才发现不值得）。
# 已知不兼容时提前退出；编译后仍由新二进制检查完整配置。
preflight_curve_compat() {
    local major
    major=$(awk -F. '{print $1}' <<<"$OPENSSL_VERSION")
    [[ "$major" -lt 4 ]] && return 0

    local conf files=() bad_found=0
    while IFS= read -r conf; do files+=("$conf"); done < <(
        { echo /etc/nginx/nginx.conf
          find /etc/nginx/conf.d /etc/nginx/sites-enabled -name '*.conf' 2>/dev/null; } \
        | while read -r f; do [[ -f "$f" ]] && echo "$f"; done | sort -u)
    [[ ${#files[@]} -eq 0 ]] && return 0

    local line curves c hit
    for conf in "${files[@]}"; do
        while IFS= read -r line; do
            curves=$(sed -E 's/.*ssl_ecdh_curve[[:space:]]+([^;]+);.*/\1/' <<<"$line" | tr ':' ' ')
            local -a hits=()
            for c in $curves; do
                for hit in $OPENSSL4_REMOVED_CURVES; do
                    [[ "$c" == "$hit" ]] && hits+=("$c")
                done
            done
            if [[ ${#hits[@]} -gt 0 ]]; then
                bad_found=1
                print_msg WARN "OpenSSL ${OPENSSL_VERSION} 已不支持这些 TLS 曲线: ${hits[*]}"
                print_msg INFO "  位置: ${conf}"
                print_msg INFO "  该行: ${line#"${line%%[![:space:]]*}"}"
                print_msg INFO "  修法: 删掉不支持的曲线即可，例如 -> ssl_ecdh_curve X25519:secp384r1;"
                print_msg INFO "  (OpenSSL 4.x 可用组: secp256r1 secp384r1 secp521r1 x25519 x448 及 ML-KEM 混合组)"
            fi
        done < <(grep -hE '^[[:space:]]*ssl_ecdh_curve[[:space:]]+[^#]*;' "$conf" 2>/dev/null)
    done
    if [[ "$bad_found" -eq 1 ]]; then
        print_msg ERROR "请先更新以上 TLS 曲线配置，再构建 OpenSSL ${OPENSSL_VERSION}"
        print_msg INFO "备选：用 $0 --openssl lts （切到 3.5.x LTS）"
        return 1
    fi
    return 0
}

# 收割历史残留编译目录。默认只删 2 天前的 nginx-build.*，避免删掉正在进行的编译；
# 编完即清的即时清理在 cleanup() 里仍然保留。独立 cron 见 nginx_build_gc.sh。
prune_stale_build_dirs() {
    local root="${1:-/var/tmp}"
    local keep_days="${NGINX_BUILD_KEEP_DAYS:-2}"
    local d n=0 freed=0
    local before_kb
    before_kb=$(df -Pk "$root" 2>/dev/null | awk 'NR==2{print $4}')
    while IFS= read -r d; do
        [[ -z "$d" ]] && continue
        freed=$((freed + $(du -sk "$d" 2>/dev/null | awk '{print $1}')))
        rm -rf -- "$d" && n=$((n+1))
    done < <(find "$root" -maxdepth 1 -mindepth 1 -type d -name 'nginx-build.*' \
                -mtime +"$keep_days" 2>/dev/null)
    if [[ "$n" -gt 0 ]]; then
        print_msg INFO "已收割 ${n} 个残留编译目录（${keep_days} 天前，释放约 $((freed/1024))MB）"
    fi
}

select_build_root() {
    # 注意：/var/tmp 会被 systemd-tmpfiles 定期清理（默认 30 天），
    #       想要可复现的构建产物请用 NGINX_BUILD_ROOT 指到持久目录。
    local free_mb candidate checked="" selected=""
    local -a candidates=()
    if [[ -n "${NGINX_BUILD_ROOT:-}" ]]; then
        case "$NGINX_BUILD_ROOT" in
            /*) candidates=("$NGINX_BUILD_ROOT") ;;
            *) print_msg ERROR "NGINX_BUILD_ROOT 必须是绝对路径: $NGINX_BUILD_ROOT"; return 1 ;;
        esac
    else
        candidates=(/var/tmp /tmp)
    fi
    for candidate in "${candidates[@]}"; do
        if [[ ! -d "$candidate" || -L "$candidate" || ! -w "$candidate" ]]; then
            checked="${checked}${candidate}: 不可用; "
            continue
        fi
        free_mb=$(df -Pm "$candidate" 2>/dev/null | awk 'NR==2 {print $4}')
        if [[ ! "$free_mb" =~ ^[0-9]+$ ]]; then
            checked="${checked}${candidate}: 无法读取空间; "
            continue
        fi
        if [[ "$free_mb" -lt 2048 ]]; then
            checked="${checked}${candidate}: ${free_mb}MB; "
            continue
        fi
        selected=$candidate
        break
    done
    if [[ -z "$selected" ]]; then
        print_msg ERROR "编译目录可用空间不足（需要至少 2048MB；${checked}）"
        print_msg INFO "请检查 df -h /var/tmp /tmp，或设置 NGINX_BUILD_ROOT=/有足够空间的目录"
        return 1
    fi
    BUILD_ROOT_SELECTED=$selected
    BUILD_ROOT_FREE_MB=$free_mb
}

preflight() {
    # root 权限检查
    if [[ $EUID -ne 0 ]]; then
        echo -e "${C_RED}❌ 此脚本必须以 root 权限运行（请使用 sudo 或切换到 root）${C_RESET}" >&2
        exit 1
    fi

    # 日志目录必须先建，后续所有 print_msg 才能写入
    mkdir -p "$(dirname "$LOG_FILE")" || { echo "❌ 无法创建日志目录"; exit 1; }
    touch "$LOG_FILE" || { echo "❌ 无法创建日志文件: $LOG_FILE"; exit 1; }
    LOG_READY=1
    RUN_STARTED=1
    configure_network_proxy
    print_step "前置检查"

    if ! command -v mktemp >/dev/null 2>&1; then
        print_msg ERROR "缺少必要命令: mktemp"
        exit 1
    fi
    if ! command -v systemctl >/dev/null 2>&1; then
        print_msg ERROR "未检测到 systemd，本脚本当前仅支持 systemd 服务管理"
        exit 1
    fi

    select_build_root || exit 1
    local selected=$BUILD_ROOT_SELECTED free_mb=$BUILD_ROOT_FREE_MB
    BUILD_DIR=$(umask 077; mktemp -d "${selected%/}/nginx-build.XXXXXX") \
        || { print_msg ERROR "无法在 $selected 创建安全的临时编译目录"; exit 1; }
    chmod 0700 "$BUILD_DIR" \
        || { print_msg ERROR "无法设置临时编译目录权限: $BUILD_DIR"; exit 1; }
    print_msg INFO "编译目录: ${BUILD_DIR}（可用 ${free_mb}MB）"
    prune_stale_build_dirs "$selected"

    # 内核版本检查（kTLS 需要 4.17+）
    local kver
    kver=$(uname -r | awk -F'[.-]' '{print $1*10000+$2*100+$3}')
    if [[ "$kver" -ge 41700 ]]; then
        KTLS_SUPPORTED=1
        print_msg INFO "内核 $(uname -r) 支持 kTLS ✓"
    else
        KTLS_SUPPORTED=0
        print_msg WARN "内核 $(uname -r) 低于 4.17，将禁用 kTLS"
    fi

    # 查询版本与确认安装前不应修改系统，因此基础查询命令必须预先可用。
    local missing=()
    for cmd in curl timeout awk grep sort tail id getent find; do
        command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
    done
    if [[ ${#missing[@]} -gt 0 ]]; then
        print_msg ERROR "缺少查询版本所需基础命令: ${missing[*]}"
        print_msg INFO "请先安装以上命令，再重新运行脚本"
        exit 1
    fi

    missing=()
    for cmd in wget tar make gcc git sed install sha256sum gpg gpgv; do
        command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
    done
    if [[ ${#missing[@]} -gt 0 ]]; then
        print_msg WARN "以下命令未找到（将在安装依赖后重新检查）: ${missing[*]}"
    fi

    # http_v3 依赖 OpenSSL 3.2+ 的 QUIC API，版本不够直接拦下
    local ossl_major ossl_minor
    ossl_major=$(awk -F. '{print $1}' <<<"$OPENSSL_VERSION")
    ossl_minor=$(awk -F. '{print $2}' <<<"$OPENSSL_VERSION")
    if (( ossl_major < 3 )) || { (( ossl_major == 3 )) && (( ossl_minor < 2 )); }; then
        print_msg ERROR "OpenSSL ${OPENSSL_VERSION} 不满足 --with-http_v3_module 要求（需 >= 3.2）"
        exit 1
    fi

    print_msg SUCCESS "前置检查完成（🖥️  CPU: ${CPU_CORES} 核 | 🐧 内核: $(uname -r) | 🔐 OpenSSL: ${OPENSSL_VERSION}）"
}

detect_nginx_identity() {
    [[ -f /etc/nginx/nginx.conf ]] || return 0

    local identity configured_user configured_group
    identity=$(awk '
        {
            sub(/#.*/, "")
            if ($1 == "user") {
                gsub(/;/, "", $2)
                gsub(/;/, "", $3)
                print $2, $3
                exit
            }
        }
    ' /etc/nginx/nginx.conf)
    configured_user=${identity%% *}
    configured_group=${identity#* }
    [[ "$configured_group" != "$identity" ]] || configured_group=""

    if [[ -z "$configured_user" ]]; then
        print_msg WARN "现有 nginx.conf 未声明 worker 用户，将沿用脚本默认值 $NGINX_USER"
        return 0
    fi
    if ! id -u "$configured_user" >/dev/null 2>&1; then
        print_msg ERROR "现有 nginx.conf 指定了不存在的用户: $configured_user"
        exit 1
    fi

    NGINX_USER="$configured_user"
    if [[ -n "$configured_group" ]]; then
        NGINX_GROUP="$configured_group"
    else
        NGINX_GROUP=$(id -gn "$configured_user") \
            || { print_msg ERROR "无法确定 $configured_user 的主组"; exit 1; }
    fi
    print_msg INFO "保留现有 Nginx worker 身份: $NGINX_USER:$NGINX_GROUP"
}

# =========================
# 🌐 网络检查（使用 curl，确保检查结果与实际下载路径一致）
# =========================
check_network() {
    print_step "网络连通性检查"
    local ok=0
    local url
    # curl 会按 HTTP(S)_PROXY、ALL_PROXY 和 NO_PROXY 的设置访问，
    # 与后续下载/版本查询使用同一条网络路径。
    for url in "https://nginx.org/download/" "https://github.com/"; do
        if curl -fsS --connect-timeout 5 --max-time 10 -o /dev/null "$url" 2>/dev/null; then
            ok=1
            print_msg INFO "连通测试通过 ➜ $url"
            break
        fi
    done
    if [[ "$ok" -eq 0 ]]; then
        print_msg ERROR "Nginx/GitHub 均无法通过当前 curl 网络路径访问"
        if [[ -n "${HTTPS_PROXY:-}${HTTP_PROXY:-}${ALL_PROXY:-}" ]]; then
            print_msg INFO "检测到代理环境变量；请检查代理地址、端口以及 NO_PROXY 是否绕过代理"
        else
            print_msg INFO "未检测到代理环境变量；请检查默认路由、防火墙或设置 HTTPS_PROXY"
        fi
        exit 1
    fi
    print_msg SUCCESS "网络连接正常 🌐"
}

# =========================
# 🖥 系统检测
# =========================
detect_os() {
    print_step "系统环境检测"
    if [[ -f /etc/os-release ]]; then
        # shellcheck source=/dev/null
        . /etc/os-release
        OS="${ID:-unknown}"
        VER="${VERSION_ID:-unknown}"
    else
        print_msg ERROR "无法检测操作系统（/etc/os-release 不存在）"
        exit 1
    fi
    print_msg SUCCESS "检测到系统: 🐧 $OS $VER"
}

# =========================
# 📦 安装依赖
# =========================
install_dependencies() {
    print_step "安装编译依赖"
    case $OS in
        ubuntu|debian)
            print_msg INFO "使用 apt 安装依赖..."
            apt-get update -qq
            apt-get install -y \
                build-essential ca-certificates zlib1g-dev \
                libpcre2-dev libssl-dev libgd-dev libgeoip-dev \
                libxslt1-dev libxml2-dev libmaxminddb-dev \
                autoconf libtool pkg-config wget curl git cmake gnupg gpgv findutils \
                || { print_msg ERROR "依赖安装失败，请检查 apt 源"; exit 1; }
            ;;
        centos|rhel|almalinux|rocky)
            print_msg INFO "使用 yum 安装依赖..."
            yum install -y epel-release
            yum install -y \
                gcc gcc-c++ make ca-certificates zlib-devel \
                pcre2-devel openssl-devel gd-devel GeoIP-devel \
                libxslt-devel libxml2-devel libmaxminddb-devel \
                wget curl git cmake autoconf libtool pkgconfig gnupg2 findutils \
                || { print_msg ERROR "依赖安装失败，请检查 yum 源"; exit 1; }
            ;;
        fedora)
            print_msg INFO "使用 dnf 安装依赖..."
            dnf install -y \
                gcc gcc-c++ make ca-certificates zlib-devel \
                pcre2-devel openssl-devel gd-devel GeoIP-devel \
                libxslt-devel libxml2-devel libmaxminddb-devel \
                wget curl git cmake autoconf libtool pkgconfig gnupg2 findutils \
                || { print_msg ERROR "依赖安装失败，请检查 dnf 源"; exit 1; }
            ;;
        *)
            print_msg ERROR "不支持的发行版: ${OS}（仅支持 ubuntu/debian/centos/rhel/almalinux/rocky/fedora）"
            exit 1
            ;;
    esac
    print_msg SUCCESS "编译依赖安装完成 📦"
}

# =========================
# 👤 创建 nginx 用户
# 修复：改为先建目录、再建用户，避免 useradd 时 home 目录不存在的警告
# =========================
create_nginx_user() {
    print_step "创建 nginx 系统用户"
    # 先确保 home 目录存在（useradd 不会自动创建 -r 用户的 home）
    mkdir -p /var/cache/nginx \
        || { print_msg ERROR "无法创建 /var/cache/nginx"; exit 1; }

    if ! getent group "$NGINX_GROUP" >/dev/null 2>&1; then
        groupadd --system "$NGINX_GROUP" \
            || { print_msg ERROR "无法创建系统组: $NGINX_GROUP"; exit 1; }
        print_msg SUCCESS "已创建系统组: $NGINX_GROUP"
    fi

    if ! id -u "$NGINX_USER" &>/dev/null; then
        local nologin_shell
        nologin_shell=$(command -v nologin 2>/dev/null || printf '/sbin/nologin')
        useradd -r -g "$NGINX_GROUP" -s "$nologin_shell" -d /var/cache/nginx \
                -c "Nginx web server" "$NGINX_USER" \
            || { print_msg ERROR "无法创建系统用户: $NGINX_USER"; exit 1; }
        print_msg SUCCESS "已创建系统用户: $NGINX_USER 👤"
    else
        print_msg INFO "nginx 用户已存在，跳过创建"
        if ! id -nG "$NGINX_USER" | tr ' ' '\n' | grep -Fxq "$NGINX_GROUP"; then
            usermod -a -G "$NGINX_GROUP" "$NGINX_USER" \
                || { print_msg ERROR "无法将 $NGINX_USER 加入 $NGINX_GROUP 组"; exit 1; }
        fi
    fi
}

# =========================
# 📁 创建必要目录
# =========================
create_directories() {
    print_step "初始化目录结构"
    local dirs=(
        /var/cache/nginx/client_temp /var/cache/nginx/proxy_temp
        /var/cache/nginx/fastcgi_temp /var/cache/nginx/uwsgi_temp
        /var/cache/nginx/scgi_temp /var/log/nginx /etc/nginx/conf.d
        /etc/nginx/sites-available /etc/nginx/sites-enabled
        /etc/nginx/default.d
    )
    for dir in "${dirs[@]}"; do
        mkdir -p "$dir" \
            || { print_msg ERROR "无法创建目录: $dir"; exit 1; }
    done
    install -d -m 0700 "$BACKUP_DIR" \
        || { print_msg ERROR "无法创建安全备份目录: $BACKUP_DIR"; exit 1; }
    if [[ ! -d /usr/share/nginx/html ]]; then
        install -d -o root -g root -m 0755 /usr/share/nginx/html \
            || { print_msg ERROR "无法创建默认站点目录"; exit 1; }
    fi
    chown -R "$NGINX_USER:$NGINX_GROUP" /var/cache/nginx 2>/dev/null \
        || { print_msg ERROR "无法设置 Nginx 缓存目录所有权"; exit 1; }
    validate_default_site_permissions
    print_msg SUCCESS "目录结构初始化完成 📁"
}

validate_default_site_permissions() {
    local insecure_path
    insecure_path=$(find /usr/share/nginx -xdev \
        \( -user "$NGINX_USER" -perm -u=w \
        -o -group "$NGINX_GROUP" -perm -g=w \
        -o -perm -o=w \) -print -quit 2>/dev/null) \
        || { print_msg ERROR "无法检查默认站点目录权限"; exit 1; }
    if [[ -n "$insecure_path" ]]; then
        print_msg ERROR "默认站点存在 Nginx worker 可写路径: $insecure_path"
        print_msg INFO "请由管理员按站点需求修正 owner/group/mode，脚本不会递归改写现有资源权限"
        exit 1
    fi
}

# =========================
# 🔍 获取 Nginx 版本
# 修复：原版用 HTML 解析，官网改版即失效且正则脆弱。
# 改为从 nginx.org/download/ 的 .tar.gz 文件列表解析，更稳定。
# =========================
get_nginx_version() {
    local channel="${1:-mainline}"
    print_msg INFO "🔍 查询 Nginx ${channel} 最新版本..." >&2

    # 从下载目录直接解析文件名，比解析 HTML 更稳定
    local listing="$BUILD_DIR/nginx-download-index.html" all_versions
    if ! curl -fsSL --connect-timeout 10 --max-time 30 \
        --retry 2 --retry-delay 2 -o "$listing" \
        "https://nginx.org/download/"; then
        rm -f "$listing"
        print_msg ERROR "无法获取版本列表，请检查网络、代理或 nginx.org 是否可达" >&2
        return 1
    fi
    all_versions=$(grep -oE 'nginx-[0-9]+\.[0-9]+\.[0-9]+\.tar\.gz' "$listing" \
        | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' \
        | sort -Vu)
    rm -f "$listing"

    if [[ -z "$all_versions" ]]; then
        print_msg ERROR "无法获取版本列表，请检查网络、代理或 nginx.org 是否可达" >&2
        return 1
    fi

    local version
    if [[ "$channel" == "stable" ]]; then
        # 次版本号为偶数 = 稳定版
        version=$(echo "$all_versions" \
            | awk -F'.' '$2 % 2 == 0 {print}' \
            | tail -1)
    else
        # 最新版（含主线，次版本号为奇数）
        version=$(echo "$all_versions" | tail -1)
    fi

    if [[ -z "$version" ]]; then
        print_msg ERROR "无法解析 ${channel} 版本" >&2
        return 1
    fi

    print_msg INFO "📌 找到版本: nginx-$version" >&2
    printf "nginx-%s" "$version"
}

# =========================
# 📥 下载与密码学校验
# 修复：--show-progress 在非 TTY（CI/cron）环境输出乱码，改为按 TTY 自动切换
# =========================
download_resource() {
    local url=$1 output=$2 desc=$3 min_size=${4:-1}
    print_msg INFO "⬇️  下载 $desc ..."

    local ok=0
    for attempt in 1 2 3; do
        rm -f "$output"
        local -a curl_args=(--fail --location --connect-timeout 15 --max-time 120
            --retry 1 --retry-delay 2 --output "$output")
        if [[ -t 1 ]]; then
            curl_args+=(--progress-bar)
        else
            curl_args+=(--silent --show-error)
        fi
        curl "${curl_args[@]}" "$url" 2>&1 | tee -a "$LOG_FILE"
        local curl_status=${PIPESTATUS[0]}
        if [[ "$curl_status" -eq 0 ]]; then
            ok=1; break
        fi
        if [[ "$attempt" -lt 3 ]]; then
            print_msg WARN "第 $attempt 次下载失败，${attempt}0 秒后重试..."
            sleep $((attempt * 10))
        fi
    done

    if [[ "$ok" -eq 0 ]]; then
        rm -f "$output"
        print_msg ERROR "❌ 下载 $desc 失败（已重试 3 次）"
        return 1
    fi

    local size
    size=$(wc -c < "$output")
    if [[ "$size" -lt "$min_size" ]]; then
        rm -f "$output"
        print_msg ERROR "❌ $desc 体积异常（${size}B，至少应为 ${min_size}B）"
        return 1
    fi

    print_msg SUCCESS "✅ 下载完成: ${desc}（$(numfmt --to=iec "$size" 2>/dev/null || echo "${size}B")）"
}

validate_tar_archive() {
    local archive=$1 desc=$2

    local archive_list
    if ! archive_list=$(tar -tzf "$archive" 2>/dev/null); then
        rm -f "$archive"
        print_msg ERROR "❌ $desc 不是有效的 tar.gz 压缩包"
        return 1
    fi
    if grep -Eq '(^/|(^|/)\.\.(/|$))' <<< "$archive_list"; then
        rm -f "$archive"
        print_msg ERROR "❌ $desc 包含不安全路径，已拒绝使用"
        return 1
    fi
}

download_verified_archive() {
    local url=$1 output=$2 desc=$3 expected_sha256=$4

    [[ "$expected_sha256" =~ ^[0-9a-f]{64}$ ]] \
        || { print_msg ERROR "$desc 缺少有效的固定 SHA-256"; return 1; }
    download_resource "$url" "$output" "$desc" 1024 || return 1

    local actual_sha256
    actual_sha256=$(sha256sum "$output" | awk '{print $1}') \
        || { rm -f "$output"; print_msg ERROR "$desc SHA-256 计算失败"; return 1; }
    if [[ "$actual_sha256" != "$expected_sha256" ]]; then
        rm -f "$output"
        print_msg ERROR "$desc SHA-256 不匹配（期望 ${expected_sha256}，实际 ${actual_sha256}）"
        return 1
    fi

    validate_tar_archive "$output" "$desc" || return 1
    print_msg SUCCESS "$desc SHA-256 校验通过 🔐"
}

download_nginx_source() {
    local version=$1 output=$2
    local signature="$output.asc"
    local keyring="$BUILD_DIR/nginx-source-signers.gpg"
    local verify_status signer
    local -a key_specs=(
        "arut|43387825DDB1BB97EC36BA5D007C8D7C15D87369"
        "pluknet|D6786CE303D9A9022998DC6CC8464D549AF75C0A"
        "sb|7338973069ED3F443F4D37DFA64FD5B17ADB39A8"
        "thresh|13C82A63B603576156E30A4EA0EA981B66B0D967"
    )

    [[ "$version" =~ ^nginx-[0-9]+\.[0-9]+\.[0-9]+$ ]] \
        || { print_msg ERROR "Nginx 版本格式非法: $version"; return 1; }
    download_resource "https://nginx.org/download/${version}.tar.gz" \
        "$output" "Nginx ${version} 源码" 1024 || return 1
    validate_tar_archive "$output" "Nginx ${version} 源码" || return 1
    download_resource "https://nginx.org/download/${version}.tar.gz.asc" \
        "$signature" "Nginx ${version} 源码签名" 128 || return 1

    : > "$keyring" || { print_msg ERROR "无法创建 Nginx 验签密钥环"; return 1; }
    chmod 0600 "$keyring" || return 1

    local spec key_name expected_fingerprint key_file key_packet actual_fingerprint
    for spec in "${key_specs[@]}"; do
        key_name=${spec%%|*}
        expected_fingerprint=${spec##*|}
        key_file="$BUILD_DIR/nginx-${key_name}.key"
        key_packet="$BUILD_DIR/nginx-${key_name}.gpg"
        download_resource "https://nginx.org/keys/${key_name}.key" \
            "$key_file" "Nginx 官方签名公钥 ${key_name}" 128 || return 1
        actual_fingerprint=$(gpg --batch --show-keys --with-colons --fingerprint \
            "$key_file" 2>> "$LOG_FILE" \
            | awk -F: '$1 == "fpr" {print $10; exit}')
        if [[ "$actual_fingerprint" != "$expected_fingerprint" ]]; then
            print_msg ERROR "Nginx 公钥 ${key_name} 指纹不匹配"
            return 1
        fi
        if ! gpg --batch --yes --dearmor --output "$key_packet" \
            "$key_file" 2>> "$LOG_FILE"; then
            print_msg ERROR "Nginx 公钥 ${key_name} 转换失败"
            return 1
        fi
        cat "$key_packet" >> "$keyring" \
            || { print_msg ERROR "Nginx 验签密钥环写入失败"; return 1; }
    done

    if ! verify_status=$(gpgv --status-fd 1 --keyring "$keyring" \
        "$signature" "$output" 2>> "$LOG_FILE"); then
        rm -f "$output" "$signature"
        print_msg ERROR "Nginx ${version} 官方签名校验失败"
        return 1
    fi
    signer=$(awk '$2 == "VALIDSIG" {print $3; exit}' <<< "$verify_status")
    case "$signer" in
        43387825DDB1BB97EC36BA5D007C8D7C15D87369|\
        D6786CE303D9A9022998DC6CC8464D549AF75C0A|\
        7338973069ED3F443F4D37DFA64FD5B17ADB39A8|\
        13C82A63B603576156E30A4EA0EA981B66B0D967) ;;
        *)
            rm -f "$output" "$signature"
            print_msg ERROR "Nginx 源码签名者不在固定白名单中: ${signer:-"未知"}"
            return 1
            ;;
    esac

    print_msg SUCCESS "Nginx ${version} 官方签名校验通过（${signer: -16}）🔐"
}

clone_pinned_repo() {
    local url=$1 destination=$2 commit=$3 desc=$4 actual_commit
    local attempt ok=0

    [[ "$commit" =~ ^[0-9a-f]{40}$ ]] \
        || { print_msg ERROR "$desc 缺少有效的固定 commit"; return 1; }
    [[ "$destination" == "$BUILD_DIR/"* ]] \
        || { print_msg ERROR "$desc 目标目录不在安全编译目录内"; return 1; }

    for attempt in 1 2 3; do
        rm -rf -- "$destination"
        local -a git_args=()
        [[ -n "$NETWORK_PROXY" ]] && git_args=(-c "http.proxy=$NETWORK_PROXY")
        if git init -q "$destination" \
            && git -C "$destination" remote add origin "$url" \
            && timeout 180 git ${git_args[@]+"${git_args[@]}"} -C "$destination" fetch --quiet --depth=1 --no-tags origin "$commit" \
            && git -C "$destination" checkout --quiet --detach FETCH_HEAD; then
            ok=1
            break
        fi
        if [[ "$attempt" -lt 3 ]]; then
            print_msg WARN "$desc 第 $attempt 次下载失败，稍后重试..."
            sleep $((attempt * 5))
        fi
    done
    if [[ "$ok" -ne 1 ]]; then
        print_msg ERROR "$desc 固定提交下载失败"
        return 1
    fi
    actual_commit=$(git -C "$destination" rev-parse HEAD 2>/dev/null || true)
    if [[ "$actual_commit" != "$commit" ]]; then
        print_msg ERROR "$desc commit 不匹配（期望 ${commit}，实际 ${actual_commit:-"未知"}）"
        return 1
    fi
    print_msg SUCCESS "$desc 固定提交校验通过（${commit:0:12}）🔐"
}

# annotated tag 优先取解引用 commit，也支持 lightweight tag。
resolve_tag_commit() {
    local repo_url=$1 tag="refs/tags/$2"
    configure_network_proxy
    local -a git_args=()
    [[ -n "$NETWORK_PROXY" ]] && git_args=(-c "http.proxy=$NETWORK_PROXY")
    timeout 30 git ${git_args[@]+"${git_args[@]}"} ls-remote --tags "$repo_url" "$tag" "$tag^{}" 2>/dev/null \
        | awk -v tag="$tag" '$2 == tag { direct=$1 } $2 == tag "^{}" { peeled=$1 }
            END { print (peeled != "" ? peeled : direct) }'
}

# =========================
# 📦 下载编译依赖模块
# =========================
download_dependencies() {
    print_step "下载编译依赖模块"
    [[ -n "$BUILD_DIR" && -d "$BUILD_DIR" && ! -L "$BUILD_DIR" ]] \
        || { print_msg ERROR "临时编译目录无效"; exit 1; }

    # --- ngx_brotli（固定提交及其 submodule commit）---
    if [[ ! -d "$BUILD_DIR/ngx_brotli" ]]; then
        print_msg INFO "📥 下载固定版本 ngx_brotli..."
        clone_pinned_repo https://github.com/google/ngx_brotli.git \
            "$BUILD_DIR/ngx_brotli" "$NGX_BROTLI_COMMIT" "ngx_brotli" \
            || exit 1
        git -C "$BUILD_DIR/ngx_brotli" submodule update \
            --init --recursive --depth=1 \
            || { print_msg ERROR "ngx_brotli submodule 下载失败"; exit 1; }
        if git -C "$BUILD_DIR/ngx_brotli" submodule status --recursive \
            | grep -Eq '^[+-U]'; then
            print_msg ERROR "ngx_brotli submodule 未处于固定提交"
            exit 1
        fi
        print_msg SUCCESS "ngx_brotli 固定版本准备完成 ✅"
    else
        print_msg INFO "ngx_brotli 已存在，跳过克隆"
    fi

    # --- ngx_http_geoip2_module（固定提交，同时提供 http 与 stream 版）---
    if [[ ! -d "$BUILD_DIR/ngx_http_geoip2_module" ]]; then
        print_msg INFO "📥 下载固定版本 ngx_http_geoip2_module..."
        clone_pinned_repo https://github.com/leev/ngx_http_geoip2_module.git \
            "$BUILD_DIR/ngx_http_geoip2_module" "$NGX_GEOIP2_COMMIT" \
            "ngx_http_geoip2_module" || exit 1
        print_msg SUCCESS "ngx_http_geoip2_module 固定版本准备完成 ✅"
    else
        print_msg INFO "ngx_http_geoip2_module 已存在，跳过克隆"
    fi

    # --- ngx_devel_kit：set-misc 的依赖，必须先于 set-misc 编入 ---
    if [[ ! -d "$BUILD_DIR/ngx_devel_kit" ]]; then
        print_msg INFO "📥 下载固定版本 ngx_devel_kit (NDK)..."
        clone_pinned_repo https://github.com/simpl/ngx_devel_kit.git \
            "$BUILD_DIR/ngx_devel_kit" "$NGX_NDK_COMMIT" "ngx_devel_kit" || exit 1
    else
        print_msg INFO "ngx_devel_kit 已存在，跳过克隆"
    fi

    # --- headers-more：more_set_headers / more_clear_headers，绕开 add_header 继承陷阱 ---
    if [[ ! -d "$BUILD_DIR/headers-more-nginx-module" ]]; then
        print_msg INFO "📥 下载固定版本 headers-more-nginx-module..."
        clone_pinned_repo https://github.com/openresty/headers-more-nginx-module.git \
            "$BUILD_DIR/headers-more-nginx-module" "$NGX_HEADERS_MORE_COMMIT" \
            "headers-more-nginx-module" || exit 1
    else
        print_msg INFO "headers-more-nginx-module 已存在，跳过克隆"
    fi

    # --- set-misc：更灵活的内置变量处理，配合 geoip 写复合 ACL ---
    if [[ ! -d "$BUILD_DIR/set-misc-nginx-module" ]]; then
        print_msg INFO "📥 下载固定版本 set-misc-nginx-module..."
        clone_pinned_repo https://github.com/openresty/set-misc-nginx-module.git \
            "$BUILD_DIR/set-misc-nginx-module" "$NGX_SET_MISC_COMMIT" \
            "set-misc-nginx-module" || exit 1
    else
        print_msg INFO "set-misc-nginx-module 已存在，跳过克隆"
    fi

    # --- ngx_cache_purge：使用 nginx-modules 维护分支，按缓存键清理---
    if [[ ! -d "$BUILD_DIR/ngx_cache_purge" ]]; then
        print_msg INFO "📥 下载固定版本 ngx_cache_purge..."
        clone_pinned_repo https://github.com/nginx-modules/ngx_cache_purge.git \
            "$BUILD_DIR/ngx_cache_purge" "$NGX_CACHE_PURGE_COMMIT" \
            "ngx_cache_purge" || exit 1
    else
        print_msg INFO "ngx_cache_purge 已存在，跳过克隆"
    fi

    # --- njs（可选）---
    if [[ "$WITH_NJS" -eq 1 ]]; then
        if [[ ! -d "$BUILD_DIR/njs" ]]; then
            print_msg INFO "📥 下载 njs ${NJS_TAG}..."
            clone_pinned_repo https://github.com/nginx/njs.git \
                "$BUILD_DIR/njs" "$NJS_COMMIT" "njs" || exit 1
        else
            print_msg INFO "njs 已存在，跳过克隆"
        fi
    fi

    # 默认版和 LTS 使用经过 SHA-256 校验的官方发布包；其他版本下载 tag 对应提交。
    if [[ ! -d "$BUILD_DIR/openssl" ]]; then
        print_msg INFO "📌 使用固定 OpenSSL: $OPENSSL_VERSION"
        if [[ -n "$OPENSSL_SHA256" ]]; then
            local openssl_tag="openssl-$OPENSSL_VERSION"
            local openssl_archive="$BUILD_DIR/$openssl_tag.tar.gz"
            download_verified_archive \
                "https://github.com/openssl/openssl/releases/download/$openssl_tag/$openssl_tag.tar.gz" \
                "$openssl_archive" "OpenSSL $OPENSSL_VERSION" "$OPENSSL_SHA256" \
                || exit 1
            tar -xzf "$openssl_archive" -C "$BUILD_DIR" \
                && mv "$BUILD_DIR/$openssl_tag" "$BUILD_DIR/openssl" \
                || { print_msg ERROR "OpenSSL 源码解压失败"; exit 1; }
            rm -f "$openssl_archive"
        else
            clone_pinned_repo https://github.com/openssl/openssl.git \
                "$BUILD_DIR/openssl" "$OPENSSL_COMMIT" "OpenSSL $OPENSSL_VERSION" || exit 1
        fi
    else
        print_msg INFO "OpenSSL 已存在，跳过下载"
    fi

    # --- PCRE2（固定 release 资产及 SHA-256）---
    if [[ ! -d "$BUILD_DIR/pcre2" ]]; then
        local pcre2_ver="$PCRE2_VERSION"
        local pcre2_tag="pcre2-${pcre2_ver}"
        local pcre2_tar="$BUILD_DIR/${pcre2_tag}.tar.gz"
        local pcre2_url="https://github.com/PCRE2Project/pcre2/releases/download/${pcre2_tag}/${pcre2_tag}.tar.gz"

        print_msg INFO "📌 使用 PCRE2: $pcre2_tag"
        download_verified_archive "$pcre2_url" "$pcre2_tar" \
            "PCRE2 $pcre2_ver" "$PCRE2_SHA256" \
            || { print_msg ERROR "PCRE2 下载失败"; exit 1; }

        local top_dir
        top_dir=$(tar -tzf "$pcre2_tar" | head -1 | cut -d/ -f1)
        tar -xzf "$pcre2_tar" -C "$BUILD_DIR" \
            || { print_msg ERROR "PCRE2 解压失败"; exit 1; }
        mv "$BUILD_DIR/$top_dir" "$BUILD_DIR/pcre2" \
            || { print_msg ERROR "PCRE2 目录重命名失败"; exit 1; }
        rm -f "$pcre2_tar"
        print_msg SUCCESS "PCRE2 $pcre2_ver 准备完成 ✅"
    else
        print_msg INFO "PCRE2 已存在，跳过下载"
    fi

    # --- zlib（固定 release 资产及 SHA-256）---
    if [[ ! -d "$BUILD_DIR/zlib" ]]; then
        local zlib_ver="$ZLIB_VERSION"
        local zlib_tar="$BUILD_DIR/zlib-${zlib_ver}.tar.gz"
        local zlib_url="https://github.com/madler/zlib/releases/download/v${zlib_ver}/zlib-${zlib_ver}.tar.gz"

        download_verified_archive "$zlib_url" "$zlib_tar" \
            "zlib $zlib_ver" "$ZLIB_SHA256" \
            || { print_msg ERROR "zlib 下载失败"; exit 1; }

        # 先获取顶层目录名再解压，避免 tar 路径假设（可移植）
        local top_dir
        top_dir=$(tar -tzf "$zlib_tar" | awk -F/ 'NR == 1 { print $1 }')
        tar -xzf "$zlib_tar" -C "$BUILD_DIR" \
            || { print_msg ERROR "zlib 解压失败"; exit 1; }
        mv "$BUILD_DIR/$top_dir" "$BUILD_DIR/zlib" \
            || { print_msg ERROR "zlib 目录重命名失败"; exit 1; }
        rm -f "$zlib_tar"
        print_msg SUCCESS "zlib $zlib_ver 准备完成 ✅"
    else
        print_msg INFO "zlib 已存在，跳过下载"
    fi
}

# =========================
# 💾 备份现有 Nginx
# =========================
backup_nginx() {
    print_step "备份现有 Nginx"
    local ts
    ts=$(date +%Y%m%d_%H%M%S)

    if [[ -x /usr/sbin/nginx ]]; then
        BINARY_WAS_PRESENT=1
        LAST_BINARY_BACKUP="$BACKUP_DIR/nginx_${ts}.bin"
        cp -p /usr/sbin/nginx "$LAST_BINARY_BACKUP" \
            || { print_msg ERROR "现有 Nginx 二进制备份失败，停止升级"; exit 1; }
        chmod 0600 "$LAST_BINARY_BACKUP" \
            || { print_msg ERROR "二进制备份权限设置失败"; exit 1; }
        print_msg INFO "二进制备份: $LAST_BINARY_BACKUP"
    else
        print_msg INFO "未检测到已安装的 Nginx，将按首次安装处理"
    fi

    if [[ -f /etc/nginx/nginx.conf ]]; then
        NGINX_CONF_WAS_PRESENT=1
        LAST_NGINX_CONF_BACKUP="$BACKUP_DIR/nginx_${ts}.conf"
        cp -p /etc/nginx/nginx.conf "$LAST_NGINX_CONF_BACKUP" \
            || { print_msg ERROR "现有 nginx.conf 备份失败，停止升级"; exit 1; }
        chmod 0600 "$LAST_NGINX_CONF_BACKUP" \
            || { print_msg ERROR "配置备份权限设置失败"; exit 1; }
    fi

    SYSTEMD_UNIT_PATH=$(systemctl show -p FragmentPath --value nginx.service 2>/dev/null || true)
    NGINX_ENABLE_STATE=$(systemctl is-enabled nginx.service 2>/dev/null || true)
    if [[ -n "$SYSTEMD_UNIT_PATH" ]]; then
        SYSTEMD_UNIT_WAS_PRESENT=1
        if [[ -f "$SYSTEMD_UNIT_PATH" ]]; then
            LAST_SYSTEMD_UNIT_BACKUP="$BACKUP_DIR/nginx_${ts}.service"
            cp -p "$SYSTEMD_UNIT_PATH" "$LAST_SYSTEMD_UNIT_BACKUP" \
                || { print_msg ERROR "现有 systemd 单元备份失败，停止升级"; exit 1; }
            chmod 0600 "$LAST_SYSTEMD_UNIT_BACKUP" \
                || { print_msg ERROR "systemd 单元备份权限设置失败"; exit 1; }
        fi
        print_msg INFO "保留现有 systemd 单元: $SYSTEMD_UNIT_PATH"
    fi

    if systemctl is-active --quiet nginx 2>/dev/null; then
        NGINX_WAS_ACTIVE=1
    fi

    if [[ -d /etc/nginx ]]; then
        local config_archive="$BACKUP_DIR/nginx_${ts}_config.tar.gz"
        if (umask 077; tar -czf "$config_archive" -C /etc nginx); then
            chmod 0600 "$config_archive" \
                || { print_msg ERROR "配置归档权限设置失败"; exit 1; }
            print_msg INFO "配置备份: $config_archive"
        else
            print_msg ERROR "Nginx 配置归档备份失败，停止升级"
            exit 1
        fi
    fi
    print_msg SUCCESS "备份完成 💾"
}

# =========================
# 🧾 构建清单（可复现性）
# /var/tmp 会被 systemd-tmpfiles 清理，源码目录早晚消失。
# 把“这次到底用了哪些版本”落盘到持久目录，下次能照着重建。
# =========================
write_build_manifest() {
    local nginx_version=$1 binary=$2
    MANIFEST_FILE="$BACKUP_DIR/manifest_$(date +%Y%m%d_%H%M%S).txt"
    {
        echo "# Nginx 构建清单"
        echo "生成时间: $(date -Is)"
        echo "主机: $(hostname)  内核: $(uname -r)  架构: $(uname -m)"
        echo "编译器: $(gcc --version 2>/dev/null | head -1)"
        echo
        echo "## Nginx"
        echo "version=$nginx_version"
        echo "source=https://nginx.org/download/${nginx_version}.tar.gz"
        echo "sha256=$(sha256sum "$BUILD_DIR/${nginx_version}.tar.gz" 2>/dev/null | awk '{print $1}')"
        echo
        echo "## 依赖"
        echo "openssl_version=$OPENSSL_VERSION"
        if [[ -n "$OPENSSL_SHA256" ]]; then
            echo "openssl_sha256=$OPENSSL_SHA256"
        else
            echo "openssl_commit=$OPENSSL_COMMIT"
        fi
        echo "pcre2_version=$PCRE2_VERSION"
        echo "pcre2_sha256=$PCRE2_SHA256"
        echo "zlib_version=$ZLIB_VERSION"
        echo "zlib_sha256=$ZLIB_SHA256"
        echo
        echo "## 第三方模块"
        echo "ngx_brotli=$(git -C "$BUILD_DIR/ngx_brotli" rev-parse HEAD 2>/dev/null)"
        echo "brotli=$(git -C "$BUILD_DIR/ngx_brotli/deps/brotli" rev-parse HEAD 2>/dev/null)"
        echo "ngx_http_geoip2_module=$(git -C "$BUILD_DIR/ngx_http_geoip2_module" rev-parse HEAD 2>/dev/null)"
        echo "ngx_devel_kit=$(git -C "$BUILD_DIR/ngx_devel_kit" rev-parse HEAD 2>/dev/null)"
        echo "headers_more=$(git -C "$BUILD_DIR/headers-more-nginx-module" rev-parse HEAD 2>/dev/null)"
        echo "set_misc=$(git -C "$BUILD_DIR/set-misc-nginx-module" rev-parse HEAD 2>/dev/null)"
        echo "ngx_cache_purge=$(git -C "$BUILD_DIR/ngx_cache_purge" rev-parse HEAD 2>/dev/null)"
        if [[ "$WITH_NJS" -eq 1 ]]; then
            echo "njs=$(git -C "$BUILD_DIR/njs" rev-parse HEAD 2>/dev/null)"
        fi
        echo
        echo "## 编译参数"
        echo "march=$NGINX_MARCH"
        echo "ktls=$KTLS_SUPPORTED"
        echo "cores=$CPU_CORES"
        echo
        echo "## configure 参数"
        "$binary" -V 2>&1
    } > "$MANIFEST_FILE" && chmod 0600 "$MANIFEST_FILE" \
        || { print_msg ERROR "无法写入构建清单: $MANIFEST_FILE"; return 1; }
    print_msg INFO "构建清单: $MANIFEST_FILE"
}

# =========================
# 🔧 检测 CPU 特性，生成最优 CFLAGS
# =========================
# 指令集：默认 auto = 按当前硬件的实测能力，落到「可移植的微架构级别」。
# 关键区别：
#   native      -> 绑定这一颗 CPU 的具体型号，换同代低频/异代机器都可能 illegal instruction
#   x86-64-v2/3/4 -> 只要求该级别的最低公共指令集，同级别机器都能跑
# 因此 auto 在 x86_64 上优先给 vN；只有显式 NGINX_MARCH=native 才恢复旧行为。
detect_cpu_flags() {
    local mode="${NGINX_MARCH:-auto}"
    case "$mode" in
        native)
            print_msg WARN "NGINX_MARCH=native：产物将绑定当前 CPU 型号，仅适合“只在本机跑”" >&2
            echo "-march=native -mtune=native"
            return 0
            ;;
        auto|"")
            ;;
        *)
            echo "-march=${mode}"
            return 0
            ;;
    esac

    local arch
    arch=$(uname -m)
    case "$arch" in
        x86_64|amd64)
            # 取全部虚拟 CPU 共有的 flags，再确认编译器接受该级别。
            local common level feature supported
            common=$(awk -F: '/^flags[[:space:]]*:/ {
                cores++
                n = split($2, flags, /[[:space:]]+/)
                for (i = 1; i <= n; i++) if (flags[i] != "") seen[flags[i]]++
            } END { for (flag in seen) if (seen[flag] == cores) printf "%s ", flag }' /proc/cpuinfo)
            local v2="cx16 lahf_lm popcnt pni ssse3 sse4_1 sse4_2"
            local v3="$v2 avx avx2 bmi1 bmi2 f16c fma abm movbe xsave"
            local v4="$v3 avx512f avx512bw avx512cd avx512dq avx512vl"
            for level in 4 3 2; do
                local requirements="v$level"
                supported=1
                for feature in ${!requirements}; do
                    if [[ " $common" != *" $feature "* ]]; then
                        supported=0
                        break
                    fi
                done
                if [[ "$supported" -eq 1 ]] && cc "-march=x86-64-v$level" -x c -fsyntax-only /dev/null >/dev/null 2>&1; then
                    print_msg INFO "指令集探测: x86-64-v$level" >&2
                    echo "-march=x86-64-v$level"
                    return 0
                fi
            done
            print_msg INFO "指令集探测: 使用编译器默认基线" >&2
            ;;
        aarch64|arm64)
            # aarch64 上 -march=native 会绑具体核心实现；用编译器默认基线最稳
            print_msg INFO "指令集探测: aarch64 → 使用编译器默认基线（不指定 -march）" >&2
            echo ""
            ;;
        *)
            print_msg INFO "指令集探测: 未知架构 ${arch} → 不指定 -march" >&2
            echo ""
            ;;
    esac
}

# 保留旧函数名，避免外部脚本调用时找不到
get_cpu_flags() { detect_cpu_flags; }

# =========================
# ⚙️  编译并安装 Nginx
# 修复：增加源码目录存在性检查，避免 cd 到不存在的路径后静默失败
# =========================
# 预编 njs 静态库（见 compile_and_install 里的说明）
prebuild_njs() {
    local njs_dir="$BUILD_DIR/njs"
    [[ -d "$njs_dir" ]] || { print_msg ERROR "njs 源码目录不存在: $njs_dir"; return 1; }
    print_step "预编译 njs 静态库"
    local njs_cflags=$1
    # 剥掉 -Wp,-D_FORTIFY_SOURCE=*：njs 自己会加，重复定义在 -Werror 下直接编译失败
    njs_cflags=$(printf '%s' "$njs_cflags" | sed -E 's/-Wp,-D_FORTIFY_SOURCE=[0-9]+//g' | tr -s ' ')
    print_msg INFO "njs CFLAGS: $njs_cflags"
    (
        cd "$njs_dir" || exit 1
        if [[ -f build/Makefile ]]; then make clean >/dev/null 2>&1 || true; fi
        CFLAGS="$njs_cflags" CC=gcc ./configure \
            --no-openssl --no-libxml2 --no-zlib --no-pcre --no-quickjs \
            >> "$LOG_FILE" 2>&1 || { echo "njs-configure-failed"; exit 1; }
        make libnjs -j"$CPU_CORES" >> "$LOG_FILE" 2>&1 || { echo "njs-make-failed"; exit 1; }
    ) || { print_msg ERROR "njs 预编译失败，详见 $LOG_FILE"; return 1; }
    if [[ ! -f "$njs_dir/build/libnjs.a" ]]; then
        print_msg ERROR "未生成 $njs_dir/build/libnjs.a"
        return 1
    fi
    print_msg SUCCESS "njs 静态库就绪（$(du -h "$njs_dir/build/libnjs.a" | awk '{print $1}')）✅"
    return 0
}

build_nginx() {
    local version=$1
    local src_dir="$BUILD_DIR/$version"
    print_step "编译安装 Nginx $version"

    # 源码目录存在性检查（修复：原版直接 cd，目录不存在时静默失败）
    if [[ ! -d "$src_dir" ]]; then
        print_msg ERROR "源码目录不存在: ${src_dir}（解压可能失败）"
        exit 1
    fi
    cd "$src_dir" || { print_msg ERROR "无法进入源码目录: $src_dir"; exit 1; }

    # --- OpenSSL 3.x ASN1_INTEGER 兼容补丁 ---
    # 背景：OpenSSL 3.x 将 ASN1_INTEGER 改为 opaque type，
    #       nginx OCSP Stapling 代码直接访问 .data/.length 会编译报错。
    local stapling_src="$src_dir/src/event/ngx_event_openssl_stapling.c"
    if grep -q "serial->data" "$stapling_src" 2>/dev/null; then
        print_msg INFO "🩹 应用 OpenSSL 3.x ASN1_INTEGER 兼容补丁..."
        sed -i 's/serial->data/ASN1_STRING_get0_data(serial)/g' "$stapling_src"
        sed -i 's/serial->length/ASN1_STRING_length(serial)/g' "$stapling_src"
        print_msg SUCCESS "补丁已应用 ✅"
    fi

    # --- 构建参数 ---
    local openssl_opts="no-nextprotoneg no-weak-ssl-ciphers"
    if [[ "$(uname -m)" == x86_64 ]]; then
        openssl_opts="$openssl_opts enable-ec_nistp_64_gcc_128"
    fi
    [[ "$KTLS_SUPPORTED" -eq 1 ]] && openssl_opts="enable-ktls $openssl_opts"
    # no-ssl3 在 OpenSSL 4.x 已成为“Deprecated options”，只在 3.x 下追加
    if [[ "$(awk -F. '{print $1}' <<<"$OPENSSL_VERSION")" -lt 4 ]]; then
        openssl_opts="$openssl_opts no-ssl3"
    fi

    local cpu_flags
    cpu_flags=$(detect_cpu_flags)
    print_msg INFO "🔧 CPU 特性标志: ${cpu_flags:-<无>}（NGINX_MARCH=${NGINX_MARCH}，架构 $(uname -m)）"

    # 修复：-O3 在部分 GCC 版本下有优化激进导致的潜在问题，改为 -O2 更稳定；
    #       移除已废弃的 --param=ssp-buffer-size（GCC 10+ 会告警）
    local cflags="-O2 -pipe -Wall -Wp,-D_FORTIFY_SOURCE=2 -fexceptions -fstack-protector-strong -fPIC $cpu_flags"

    local -a add_modules=(
        --add-module="$BUILD_DIR/ngx_brotli"
        --add-module="$BUILD_DIR/ngx_http_geoip2_module"
        --add-module="$BUILD_DIR/ngx_devel_kit"
        --add-module="$BUILD_DIR/headers-more-nginx-module"
        --add-module="$BUILD_DIR/set-misc-nginx-module"
        --add-module="$BUILD_DIR/ngx_cache_purge"
    )
    [[ "$WITH_NJS" -eq 1 ]] && add_modules+=(--add-module="$BUILD_DIR/njs/nginx")

    print_msg INFO "⚙️  配置编译选项..."
    local brotli_dir="$BUILD_DIR/ngx_brotli/deps/brotli"
    print_msg INFO "编译 Brotli 静态库..."
    cmake -S "$brotli_dir" -B "$brotli_dir/out" \
        -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF \
        -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DCMAKE_C_FLAGS_RELEASE="$cflags -DNDEBUG" \
        >> "$LOG_FILE" 2>&1 \
        && cmake --build "$brotli_dir/out" --target brotlienc --parallel "$CPU_CORES" \
            >> "$LOG_FILE" 2>&1 \
        || { print_msg ERROR "Brotli 静态库编译失败，详见 $LOG_FILE"; exit 1; }

    ./configure \
        --prefix=/etc/nginx \
        --sbin-path=/usr/sbin/nginx \
        --modules-path=/usr/lib/nginx/modules \
        --conf-path=/etc/nginx/nginx.conf \
        --error-log-path=/var/log/nginx/error.log \
        --http-log-path=/var/log/nginx/access.log \
        --pid-path=/run/nginx.pid \
        --lock-path=/run/nginx.lock \
        --http-client-body-temp-path=/var/cache/nginx/client_temp \
        --http-proxy-temp-path=/var/cache/nginx/proxy_temp \
        --http-fastcgi-temp-path=/var/cache/nginx/fastcgi_temp \
        --http-uwsgi-temp-path=/var/cache/nginx/uwsgi_temp \
        --http-scgi-temp-path=/var/cache/nginx/scgi_temp \
        --user="$NGINX_USER" \
        --group="$NGINX_GROUP" \
        --with-compat \
        --with-file-aio \
        --with-threads \
        --with-http_addition_module \
        --with-http_auth_request_module \
        --with-http_dav_module \
        --with-http_degradation_module \
        --with-http_gunzip_module \
        --with-http_gzip_static_module \
        --with-http_random_index_module \
        --with-http_realip_module \
        --with-http_secure_link_module \
        --with-http_slice_module \
        --with-http_ssl_module \
        --with-http_stub_status_module \
        --with-http_sub_module \
        --with-http_v2_module \
        --with-http_v3_module \
        --with-stream \
        --with-stream_realip_module \
        --with-stream_ssl_module \
        --with-stream_ssl_preread_module \
        --without-http_autoindex_module \
        --without-http_userid_module \
        --with-pcre="$BUILD_DIR/pcre2" \
        --with-pcre-jit \
        --with-openssl="$BUILD_DIR/openssl" \
        --with-openssl-opt="$openssl_opts" \
        --with-zlib="$BUILD_DIR/zlib" \
        "${add_modules[@]}" \
        --with-cc-opt="$cflags" \
        --with-ld-opt="-Wl,-z,relro,-z,now" \
        || { print_msg ERROR "configure 失败，详情请查看: $LOG_FILE"; exit 1; }

    # njs 必须“先单独编出 build/libnjs.a”，否则 nginx 生成的规则会用
    # CC="gcc -fsigned-char" 带入空格，njs 的 configure 用 command -v 判定编译器会失败；
    # 另外 njs 自带 -Wp,-D_FORTIFY_SOURCE 且开 -Werror，与我们的同名宏冲突。
    # 所以：用干净的 CC 和剥掉该宏的 CFLAGS 预编，之后 nginx 的 make 会认为目标已最新而跳过。
    if [[ "$WITH_NJS" -eq 1 ]]; then
        prebuild_njs "$cflags" || { print_msg ERROR "njs 预编译失败，可用 --no-njs 跳过 njs"; exit 1; }
    fi

    print_msg INFO "🔨 开始编译（使用 ${CPU_CORES} 核心并行，预计需要几分钟）..."
    make -j"$CPU_CORES" 2>&1 | tee -a "$LOG_FILE" \
        || { print_msg ERROR "编译失败，请查看: $LOG_FILE"; exit 1; }

    assert_nginx_build "$src_dir/objs/nginx" || exit 1
}

compile_and_install() {
    local version=$1 src_dir="$BUILD_DIR/$1"
    build_nginx "$version"

    # 安装前先验证新二进制。升级时无需提前停止旧进程，避免安装失败造成停机。
    if [[ -f /etc/nginx/nginx.conf ]]; then
        print_msg INFO "🧪 使用新编译二进制预检现有配置..."
        "$src_dir/objs/nginx" -t -c /etc/nginx/nginx.conf 2>&1 | tee -a "$LOG_FILE" \
            || { print_msg ERROR "新二进制无法加载现有配置，已取消安装"; exit 1; }
    elif ! "$src_dir/objs/nginx" -V >/dev/null 2>&1; then
        print_msg ERROR "新编译二进制自检失败"
        exit 1
    fi

    write_build_manifest "$version" "$src_dir/objs/nginx" || exit 1

    backup_nginx
    INSTALL_PENDING=1
    make install 2>&1 | tee -a "$LOG_FILE" \
        || { print_msg ERROR "make install 失败"; exit 1; }
    print_msg SUCCESS "Nginx $version 安装完成 🎉"
}

rollback_installation() {
    [[ "$INSTALL_PENDING" -eq 1 ]] || return 0
    INSTALL_PENDING=0
    local failed=0
    local restore_tmp=""

    print_msg WARN "安装未完成，正在恢复升级前状态..."

    if [[ "$SERVICE_RESTART_ATTEMPTED" -eq 1 && "$NGINX_WAS_ACTIVE" -eq 0 ]]; then
        systemctl stop nginx >/dev/null 2>&1 || failed=1
    fi

    if [[ "$BINARY_WAS_PRESENT" -eq 1 ]]; then
        if [[ -f "$LAST_BINARY_BACKUP" ]] && restore_tmp=$(mktemp /usr/sbin/.nginx.restore.XXXXXX); then
            cp -p "$LAST_BINARY_BACKUP" "$restore_tmp" \
                && chmod 0755 "$restore_tmp" \
                && mv -f "$restore_tmp" /usr/sbin/nginx \
                || failed=1
            rm -f "$restore_tmp"
        else
            failed=1
        fi
    else
        rm -f /usr/sbin/nginx || failed=1
    fi

    # make install 和 create_nginx_config 都保留已有 nginx.conf。
    if [[ "$NGINX_CONF_WAS_PRESENT" -eq 0 ]]; then
        rm -f /etc/nginx/nginx.conf || failed=1
    fi

    if [[ "$SYSTEMD_UNIT_WRITE_ATTEMPTED" -eq 1 ]]; then
        systemctl disable nginx.service >/dev/null 2>&1 || true
        rm -f /etc/systemd/system/nginx.service || failed=1
        systemctl daemon-reload >/dev/null 2>&1 || failed=1
    fi

    if [[ "$SERVICE_RESTART_ATTEMPTED" -eq 1 && "$NGINX_WAS_ACTIVE" -eq 1 ]]; then
        systemctl restart nginx >/dev/null 2>&1 || failed=1
    fi

    if [[ "$failed" -eq 0 ]]; then
        print_msg SUCCESS "升级前状态已恢复"
        return 0
    fi

    print_msg ERROR "自动回滚不完整，请使用 $BACKUP_DIR 中的备份手动恢复"
    return 1
}

# =========================
# 📝 创建默认 nginx.conf（仅首次安装时）
# =========================
create_nginx_config() {
    # make install 已为首次安装生成上游配置，按安装前的备份状态判断。
    if [[ "$NGINX_CONF_WAS_PRESENT" -eq 1 ]]; then
        print_msg INFO "nginx.conf 已存在，跳过创建（保留现有配置）"
        return 0
    fi
    print_step "创建默认 nginx.conf"
    local conf_tmp="$BUILD_DIR/nginx.conf.new"
    cat > "$conf_tmp" <<EOF
user ${NGINX_USER};
worker_processes auto;
worker_rlimit_nofile 65535;
error_log /var/log/nginx/error.log notice;
pid /run/nginx.pid;

events {
    worker_connections 4096;
    use epoll;
    multi_accept on;
}

http {
    log_format main '\$remote_addr - \$remote_user [\$time_local] "\$request" '
                    '\$status \$body_bytes_sent "\$http_referer" '
                    '"\$http_user_agent" "\$http_x_forwarded_for"';
    access_log /var/log/nginx/access.log main;

    sendfile            on;
    tcp_nopush          on;
    tcp_nodelay         on;
    keepalive_timeout   65;
    types_hash_max_size 4096;
    server_tokens       off;

    gzip on;
    gzip_vary on;
    gzip_types text/plain text/css application/json application/javascript application/xml;

    include /etc/nginx/mime.types;
    default_type application/octet-stream;
    include /etc/nginx/conf.d/*.conf;
    include /etc/nginx/sites-enabled/*;

    server {
        listen 80 default_server;
        listen [::]:80 default_server;
        server_name _;
        root /usr/share/nginx/html;
        include /etc/nginx/default.d/*.conf;

        location / { index index.html index.htm; }
    }
}
EOF
    install -m 0644 "$conf_tmp" /etc/nginx/nginx.conf \
        || { print_msg ERROR "默认 nginx.conf 写入失败"; exit 1; }
    cat > "$BUILD_DIR/index.html.new" <<'HTML'
<!DOCTYPE html><html><head><title>Welcome to nginx!</title></head>
<body><h1>Welcome to nginx!</h1><p>Nginx is successfully installed and working.</p></body></html>
HTML
    if [[ ! -e /usr/share/nginx/html/index.html ]]; then
        install -o root -g root -m 0644 "$BUILD_DIR/index.html.new" \
            /usr/share/nginx/html/index.html \
            || { print_msg ERROR "默认首页写入失败"; exit 1; }
    else
        print_msg INFO "默认首页已存在，保留现有文件"
    fi
    validate_default_site_permissions
    print_msg SUCCESS "默认 nginx.conf 创建完成 📝"
}

# =========================
# 🔧 创建 / 更新 systemd 服务
# =========================
create_systemd_service() {
    print_step "配置 systemd 服务"
    if [[ "$SYSTEMD_UNIT_WAS_PRESENT" -eq 1 ]]; then
        print_msg INFO "检测到现有 nginx.service，保留自定义服务定义"
        return 0
    fi

    local unit_tmp="$BUILD_DIR/nginx.service.new"
    cat > "$unit_tmp" <<'EOF'
[Unit]
Description=The nginx HTTP and reverse proxy server
After=syslog.target network-online.target remote-fs.target nss-lookup.target
Wants=network-online.target

[Service]
Type=forking
PIDFile=/run/nginx.pid
ExecStartPre=/usr/sbin/nginx -t
ExecStart=/usr/sbin/nginx
ExecReload=/usr/sbin/nginx -s reload
ExecStop=/bin/kill -s QUIT $MAINPID
PrivateTmp=true
Restart=on-failure
RestartSec=5s

[Install]
WantedBy=multi-user.target
EOF
    SYSTEMD_UNIT_WRITE_ATTEMPTED=1
    install -m 0644 "$unit_tmp" /etc/systemd/system/nginx.service \
        || { print_msg ERROR "systemd 服务文件写入失败"; exit 1; }
    systemctl daemon-reload \
        || { print_msg ERROR "systemd daemon-reload 失败"; exit 1; }
    print_msg SUCCESS "systemd 服务文件已写入并重载 ✅"
}

# =========================
# ✅ 验证安装
# 修复：原版 sleep 1 太短，低配机器服务还未启动就误判失败
#       改为轮询等待，最多 15 秒
# =========================
verify_installation() {
    print_step "验证安装"

    print_msg INFO "🔍 测试 nginx 配置语法..."
    if ! /usr/sbin/nginx -t 2>&1 | tee -a "$LOG_FILE"; then
        print_msg ERROR "Nginx 配置测试失败，请检查配置文件"
        exit 1
    fi

    if [[ "$SYSTEMD_UNIT_WAS_PRESENT" -eq 1 ]]; then
        print_msg INFO "保留升级前的开机启动状态: ${NGINX_ENABLE_STATE:-unknown}"
    fi

    if [[ "$BINARY_WAS_PRESENT" -eq 1 && "$NGINX_WAS_ACTIVE" -eq 0 ]]; then
        print_msg INFO "升级前 Nginx 未运行，已保留停止状态"
        return 0
    fi

    SERVICE_RESTART_ATTEMPTED=1
    if ! systemctl restart nginx 2>&1 | tee -a "$LOG_FILE"; then
        print_msg ERROR "Nginx 重启失败"
        exit 1
    fi

    # 轮询等待服务就绪（最多等 15 秒）
    local waited=0
    while ! systemctl is-active --quiet nginx 2>/dev/null && [[ $waited -lt 15 ]]; do
        sleep 1; ((waited++))
        print_msg INFO "⏳ 等待 Nginx 启动... (${waited}s)"
    done

    if systemctl is-active --quiet nginx; then
        print_msg SUCCESS "🚀 Nginx 服务运行正常（启动耗时 ${waited}s）"
    else
        print_msg ERROR "Nginx 服务启动失败，最近 30 条日志如下："
        journalctl -u nginx -n 30 --no-pager | tee -a "$LOG_FILE"
        exit 1
    fi

    if [[ "$SYSTEMD_UNIT_WAS_PRESENT" -eq 0 ]]; then
        systemctl enable nginx 2>&1 | tee -a "$LOG_FILE" \
            || print_msg WARN "无法设置 Nginx 开机启动，请稍后手动检查"
    fi

    assert_nginx_build "/proc/$(systemctl show nginx --property=MainPID --value)/exe" || exit 1
}

assert_nginx_build() {
    local binary=$1 conf_line built_openssl token path
    conf_line=$("$binary" -V 2>&1) \
        || { print_msg ERROR "读取 Nginx 编译信息失败: $binary"; return 1; }
    built_openssl=$(awk '/^built with OpenSSL / {print $4}' <<<"$conf_line")
    if [[ "$built_openssl" != "$OPENSSL_VERSION" ]]; then
        print_msg ERROR "Nginx OpenSSL 版本为 ${built_openssl:-未知}，预期 $OPENSSL_VERSION"
        return 1
    fi

    local -a required=(
        --with-http_v3_module --with-http_degradation_module
        --without-http_autoindex_module --without-http_userid_module
    )
    for path in ngx_brotli ngx_http_geoip2_module ngx_devel_kit headers-more-nginx-module set-misc-nginx-module ngx_cache_purge; do
        required+=("--add-module=$BUILD_DIR/$path")
    done
    [[ "$WITH_NJS" -eq 1 ]] && required+=("--add-module=$BUILD_DIR/njs/nginx")
    conf_line=$(sed -n 's/^configure arguments: / /p' <<<"$conf_line")
    for token in "${required[@]}"; do
        if [[ "$conf_line " != *" $token "* ]]; then
            print_msg ERROR "缺少编译参数: $token"
            return 1
        fi
    done
    for token in --with-mail --with-mail=dynamic --with-mail_ssl_module --with-http_flv_module --with-http_mp4_module; do
        if [[ "$conf_line " == *" $token "* ]]; then
            print_msg ERROR "发现已禁用的编译参数: $token"
            return 1
        fi
    done
    print_msg SUCCESS "已核对 Nginx 编译参数及 OpenSSL $OPENSSL_VERSION"
}

# =========================
# 📊 安装摘要
# =========================
show_summary() {
    local ver modules
    ver=$(/usr/sbin/nginx -v 2>&1 | grep -oE "[0-9]+\.[0-9]+\.[0-9]+" | head -1)
    modules=$(/usr/sbin/nginx -V 2>&1 | grep -oE '\-\-with-[a-z_]+' | wc -l)
    echo -e "\n${C_CYAN}╔══════════════════════════════════════════════╗${C_RESET}"
    echo -e "${C_CYAN}║${C_GREEN}  🎉 Nginx $ver 安装完成！                    ${C_CYAN}║${C_RESET}"
    echo -e "${C_CYAN}╠══════════════════════════════════════════════╣${C_RESET}"
    echo -e "${C_CYAN}║${C_RESET}  📄 配置文件 : /etc/nginx/nginx.conf         ${C_CYAN}║${C_RESET}"
    echo -e "${C_CYAN}║${C_RESET}  📂 日志目录 : /var/log/nginx/               ${C_CYAN}║${C_RESET}"
    echo -e "${C_CYAN}║${C_RESET}  🔑 PID 文件 : /run/nginx.pid                ${C_CYAN}║${C_RESET}"
    echo -e "${C_CYAN}║${C_RESET}  🔐 OpenSSL  : ${OPENSSL_VERSION}                        ${C_CYAN}║${C_RESET}"
    echo -e "${C_CYAN}║${C_RESET}  🧩 编译模块 : ${modules} 个                          ${C_CYAN}║${C_RESET}"
    echo -e "${C_CYAN}║${C_RESET}  ⚙️  指令集   : ${NGINX_MARCH}  ($(uname -m))            ${C_CYAN}║${C_RESET}"
    echo -e "${C_CYAN}║${C_RESET}  🧾 构建清单 : ${MANIFEST_FILE:-未生成}  ${C_CYAN}║${C_RESET}"
    echo -e "${C_CYAN}║${C_RESET}  📋 安装日志 : $LOG_FILE  ${C_CYAN}║${C_RESET}"
    echo -e "${C_CYAN}╠══════════════════════════════════════════════╣${C_RESET}"
    echo -e "${C_CYAN}║${C_RESET}  🛠  服务管理命令：                           ${C_CYAN}║${C_RESET}"
    echo -e "${C_CYAN}║${C_RESET}    启动: systemctl start  nginx              ${C_CYAN}║${C_RESET}"
    echo -e "${C_CYAN}║${C_RESET}    停止: systemctl stop   nginx              ${C_CYAN}║${C_RESET}"
    echo -e "${C_CYAN}║${C_RESET}    重载: systemctl reload nginx              ${C_CYAN}║${C_RESET}"
    echo -e "${C_CYAN}║${C_RESET}    状态: systemctl status nginx              ${C_CYAN}║${C_RESET}"
    echo -e "${C_CYAN}╚══════════════════════════════════════════════╝${C_RESET}\n"
}

# =========================
# 🧹 清理 & 错误诊断
# 修复：DEBUG=1 时保留 BUILD_DIR 方便排查；正常模式才清理
# =========================
cleanup() {
    local code=$?
    if [[ "$code" -ne 0 && "$INSTALL_PENDING" -eq 1 ]]; then
        rollback_installation || true
    fi
    if [[ "${DEBUG:-0}" == "1" && -n "$BUILD_DIR" ]]; then
        print_msg WARN "🐛 DEBUG 模式：保留临时目录 $BUILD_DIR 供排查"
    elif [[ -n "$BUILD_DIR" && -d "$BUILD_DIR" ]]; then
        print_msg INFO "🧹 清理临时编译目录..."
        rm -rf "$BUILD_DIR"
    fi
    if [[ $code -ne 0 && "$RUN_STARTED" -eq 1 ]]; then
        echo -e "\n${C_RED}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${C_RESET}"
        print_msg ERROR "安装失败（退出码: ${code}），诊断建议："
        echo -e "  1️⃣  查看完整日志 : tail -80 $LOG_FILE"
        echo -e "  2️⃣  检查外网连通 : curl -I https://nginx.org"
        echo -e "  3️⃣  检查磁盘空间 : df -h /var/tmp /tmp /usr"
        echo -e "  4️⃣  检查内存余量 : free -h"
        echo -e "  5️⃣  回退 OpenSSL : $0 --openssl lts   （切到 LTS 分支 3.5.x 重编）"
        if [[ "$0" == /proc/self/fd/* || "$0" == /dev/fd/* ]]; then
            echo -e "  6️⃣  开启调试模式 : DEBUG=1 bash <(curl -fsSL https://raw.githubusercontent.com/BuBuXSY/Shell_Tools/main/Auto_Upgrade_Nginx.sh)"
        else
            echo -e "  6️⃣  开启调试模式 : DEBUG=1 bash $0"
        fi
        echo -e "${C_RED}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${C_RESET}\n"
    fi
    return 0
}
trap cleanup EXIT

# =========================
# 🚀 主流程
# =========================
main() {
    parse_args "$@"

    if [[ "$PLAN_ONLY" -eq 1 ]]; then
        printf 'Nginx 升级预览\n当前版本: '
        if command -v nginx >/dev/null 2>&1; then nginx -v 2>&1; else printf '未安装\n'; fi
        printf '当前 OpenSSL: '
        if command -v nginx >/dev/null 2>&1; then
            nginx -V 2>&1 | grep -oE 'built with OpenSSL [0-9.]+' || printf '未知\n'
        else
            printf '未知\n'
        fi
        printf '目标通道: %s\n' "${VERSION_CHANNEL:-"交互选择"}"
        printf '目标 OpenSSL: %s\n' "$OPENSSL_VERSION"
        printf 'PCRE2: %s | zlib: %s | njs: %s\n' "$PCRE2_VERSION" "$ZLIB_VERSION" \
            "$([[ "$WITH_NJS" -eq 1 ]] && echo "$NJS_TAG" || echo 关闭)"
        printf '指令集: %s\n' "$NGINX_MARCH"
        printf '变更范围: Nginx 二进制、配置、systemd 服务；执行前会备份并验证，失败时回滚。\n'
        return 0
    fi

    if [[ "$(uname -s)" != Linux || -f /etc/openwrt_release ]]; then
        printf '❌ 当前源码安装流程面向常规 Linux 发行版；macOS 请使用 brew install nginx，OpenWrt 请使用 opkg install nginx。\n' >&2
        return 1
    fi

    echo -e "\n${C_CYAN}╔══════════════════════════════════════════════╗${C_RESET}"
    echo -e "${C_CYAN}║${C_GREEN}   🌉 Nginx 编译安装脚本 v3.1                 ${C_CYAN}║${C_RESET}"
    echo -e "${C_CYAN}║${C_RESET}   By BuBuXSY | License: MIT                  ${C_CYAN}║${C_RESET}"
    echo -e "${C_CYAN}╚══════════════════════════════════════════════╝${C_RESET}\n"

    preflight_curve_compat || return 1
    preflight
    trap 'exit 130' INT
    trap 'exit 143' TERM
    check_network
    detect_os
    detect_nginx_identity

    # --- 版本选择 ---
    local target_version
    if [[ -z "$VERSION_CHANNEL" ]]; then
        echo -e "\n${C_YELLOW}📦 请选择安装的 Nginx 版本通道：${C_RESET}"
        echo    "   1️⃣   最新主线版本（含新功能，适合测试 / 尝鲜）"
        echo    "   2️⃣   最新稳定版本（推荐生产环境）"
        read -rp "$(echo -e "${C_CYAN}▶ 请输入 [1/2]（默认 1）：${C_RESET}")" ver_choice || ver_choice=""
        case "${ver_choice:-1}" in
            1) VERSION_CHANNEL="mainline" ;;
            2) VERSION_CHANNEL="stable" ;;
            *) print_msg ERROR "无效选择，仅支持 1 或 2"; exit 2 ;;
        esac
    fi

    if [[ "$VERSION_CHANNEL" == "stable" ]]; then
        target_version=$(get_nginx_version stable) \
            || { print_msg ERROR "无法确定 stable 目标版本，已停止安装"; exit 1; }
    else
        target_version=$(get_nginx_version mainline) \
            || { print_msg ERROR "无法确定 mainline 目标版本，已停止安装"; exit 1; }
    fi

    # --- 对比当前版本 ---
    local installed_version="未安装"
    if [[ -x /usr/sbin/nginx ]]; then
        installed_version=$(/usr/sbin/nginx -v 2>&1 \
            | grep -oE "nginx/[0-9]+\.[0-9]+\.[0-9]+" \
            | awk -F/ '{print "nginx-"$2}')
    fi

    echo -e "\n${C_BLUE}📌 当前版本：${C_YELLOW}${installed_version}${C_RESET}"
    echo -e "${C_BLUE}📌 目标版本：${C_GREEN}${target_version}${C_RESET}"
    echo -e "${C_BLUE}📌 目标 OpenSSL：${C_GREEN}${OPENSSL_VERSION}${C_RESET}\n"

    if [[ "$installed_version" == "$target_version" ]]; then
        print_msg WARN "⚠️  当前已是最新版本 $target_version"
        if [[ "$ASSUME_YES" -ne 1 ]]; then
            read -rp "$(echo -e "${C_YELLOW}❓ 是否仍要重新编译安装？[y/N]：${C_RESET}")" confirm || confirm=""
            [[ "$(printf '%s' "$confirm" | tr '[:upper:]' '[:lower:]')" != "y" ]] && { print_msg INFO "已取消，退出 👋"; exit 0; }
        fi
    else
        if [[ "$ASSUME_YES" -ne 1 ]]; then
            read -rp "$(echo -e "${C_YELLOW}❓ 确认安装 ${target_version}？[Y/n]：${C_RESET}")" confirm || confirm=""
            case "$(printf '%s' "$confirm" | tr '[:upper:]' '[:lower:]')" in
                ""|y|yes) ;;
                n|no) print_msg INFO "已取消，退出 👋"; exit 0 ;;
                *) print_msg ERROR "无效确认输入，请输入 y 或 n"; exit 2 ;;
            esac
        fi
    fi

    # --- 执行安装流程 ---
    install_dependencies
    create_nginx_user
    create_directories
    download_dependencies

    # 下载 Nginx 源码
    local tar_file="$BUILD_DIR/${target_version}.tar.gz"
    download_nginx_source "$target_version" "$tar_file" \
        || { print_msg ERROR "源码下载失败"; exit 1; }

    print_msg INFO "📂 解压源码..."
    tar -xzf "$tar_file" -C "$BUILD_DIR" \
        || { print_msg ERROR "源码解压失败（tar 文件可能不完整）"; exit 1; }
    # 注意：清单里要用这个 tar 的 sha256，所以放到 compile_and_install 之后再删
    compile_and_install "$target_version"
    rm -f "$tar_file"
    create_nginx_config
    create_systemd_service
    verify_installation
    INSTALL_PENDING=0
    show_summary
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
