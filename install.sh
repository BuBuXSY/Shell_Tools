#!/bin/sh
# 🍱 ShellBento 用户目录安装脚本
# 功能：安装统一工具台；显式选择时，仅从现有软件源补 Git/Bash。
# By: BuBuXSY
# Version: 2026-12-15
set -eu

repo='https://github.com/BuBuXSY/ShellBento.git'
channel=stable
target=''
apply=0
open=0
install_deps=0
router_root=0
GREEN='' RED='' YELLOW='' reset=''
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-dumb}" != dumb ]; then
    GREEN=$(printf '\033[32m'); RED=$(printf '\033[31m')
    YELLOW=$(printf '\033[33m'); reset=$(printf '\033[0m')
fi

usage() {
    cat <<'HELP'
🍱 ShellBento · 统一安装入口
  sh install.sh [--channel stable|preview] [--dir /absolute/path] [--apply] [--open]
                [--install-deps] [--allow-openwrt-root]

  默认          只显示计划；不下载仓库、不调用安装命令。
  --apply       将 Git 仓库检出到新目录；不覆盖现有文件。
  --install-deps 配合 --apply，用系统已有的软件源补齐缺失的 Git/Bash。
  --open        与 --apply 搭配，安装后打开交互菜单。
  --dir         默认 ~/.local/share/ShellBento。
  --channel     stable = main；preview = 旧的 p0-p1-positioning 预览分支。
  --allow-openwrt-root 仅供只有 root 账号的 OpenWrt；与 --apply 配合。
  --help        显示帮助。

不添加软件源、不修改 shell 配置。Windows 原生请使用 PowerShell 向导。
HELP
}

err() { printf '%s❌ %s%s\n' "$RED" "$1" "$reset" >&2; }
has() { command -v "$1" >/dev/null 2>&1; }

detect_platform() {
    case "$(uname -s)" in
        Darwin) printf 'macos\n' ;;
        Linux)
            if [ -f /etc/openwrt_release ] ||
                grep -Eq '^ID=("openwrt"|openwrt)$' /etc/os-release 2>/dev/null; then
                printf 'openwrt\n'
            else
                printf 'linux\n'
            fi ;;
        *) printf 'unsupported\n' ;;
    esac
}

detect_manager() {
    case "$1" in
        macos) managers='brew' ;;
        openwrt) managers='apk opkg' ;;
        linux) managers='apt-get dnf yum pacman zypper apk' ;;
        *) managers='' ;;
    esac
    for candidate in $managers; do
        if has "$candidate"; then printf '%s\n' "$candidate"; return 0; fi
    done
    printf 'none\n'
}

detect_missing() {
    need_bash=0 need_git=0 need_http=0 need_ca=0
    bash_bin=$(command -v bash 2>/dev/null || true)
    git_bin=$(command -v git 2>/dev/null || true)
    [ -n "$bash_bin" ] || need_bash=1
    [ -n "$git_bin" ] || need_git=1

    # Avoid invoking the macOS Git stub if developer tools are not set up.
    if [ "$platform" = macos ] && [ "$git_bin" = /usr/bin/git ] &&
        ! /usr/bin/xcode-select -p >/dev/null 2>&1; then
        if [ "$manager" = brew ] && brew_git="$(brew --prefix git 2>/dev/null)/bin/git" &&
            [ -x "$brew_git" ] && [ "$brew_git" != /bin/git ]; then
            git_bin=$brew_git
        else
            need_git=1
        fi
    fi

    if [ "$platform" = openwrt ]; then
        git_helpers=''
        if [ "$need_git" -eq 0 ]; then git_helpers=$("$git_bin" --exec-path 2>/dev/null || true); fi
        if [ -z "$git_helpers" ] || [ ! -x "$git_helpers/git-remote-https" ]; then need_http=1; fi
        if [ ! -r /etc/ssl/certs/ca-certificates.crt ] && [ ! -r /etc/ssl/cert.pem ]; then need_ca=1; fi
    fi
    packages=''
    [ "$need_bash" -eq 0 ] || packages="$packages bash"
    [ "$need_git" -eq 0 ] || packages="$packages git"
    [ "$need_http" -eq 0 ] || packages="$packages git-http"
    [ "$need_ca" -eq 0 ] || packages="$packages ca-bundle"
}

run_admin() {
    if [ "$uid" -eq 0 ]; then "$@"
    elif has sudo; then sudo "$@"
    else err '缺少 sudo；请先让管理员用本机包管理器补齐依赖。'; return 1
    fi
}

apply_dependencies() {
    # Package names are fixed above; never pass untrusted input to a package manager.
    set --
    [ "$need_bash" -eq 0 ] || set -- "$@" bash
    [ "$need_git" -eq 0 ] || set -- "$@" git
    [ "$need_http" -eq 0 ] || set -- "$@" git-http
    [ "$need_ca" -eq 0 ] || set -- "$@" ca-bundle
    [ "$#" -gt 0 ] || return 0
    case "$manager" in
        brew) HOMEBREW_NO_AUTO_UPDATE=1 brew install "$@" ;;
        apt-get) run_admin apt-get install "$@" ;;
        dnf) run_admin dnf install "$@" ;;
        yum) run_admin yum install "$@" ;;
        pacman) run_admin pacman -S --needed "$@" ;;
        zypper) run_admin zypper install "$@" ;;
        apk) run_admin apk add "$@" ;;
        opkg) run_admin opkg install "$@" ;;
        *) err '找不到支持的包管理器；先手动安装所列依赖。'; return 1 ;;
    esac
}

print_quoted() {
    value=$1
    printf "'"
    while case "$value" in *"'"*) true;; *) false;; esac; do
        printf "%s'\\\\''" "${value%%\'*}"
        value=${value#*\'}
    done
    printf "%s'" "$value"
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --channel)
            [ "$#" -ge 2 ] || { err '--channel 缺少值'; exit 2; }
            channel=$2; shift ;;
        --dir)
            [ "$#" -ge 2 ] || { err '--dir 需要新的绝对路径'; exit 2; }
            case "$2" in /) err '--dir 不允许指向根目录'; exit 2;; /*) target=${2%/};; *) err '--dir 需要新的绝对路径'; exit 2;; esac
            shift ;;
        --apply) apply=1 ;;
        --open) open=1 ;;
        --install-deps) install_deps=1 ;;
        --allow-openwrt-root) router_root=1 ;;
        --help|-h) usage; exit 0 ;;
        *) err "未知参数：$1"; exit 2 ;;
    esac
    shift
done
case "$channel" in
    stable) branch=main ;;
    preview) branch=p0-p1-positioning ;;
    *) err '频道只支持 stable 或 preview'; exit 2 ;;
esac
if [ -z "$target" ]; then target="${HOME:?需要 HOME}/.local/share/ShellBento"; fi
case "$target/" in
    /*/../*|/*/./*|*//*|*[[:cntrl:]]*) err '请检查目录：不能包含相对路径段、重复斜线或控制字符。'; exit 2 ;;
esac
if [ "$open" -eq 1 ] && [ "$apply" -eq 0 ]; then err '--open 必须搭配 --apply'; exit 2; fi

platform=$(detect_platform)
manager=$(detect_manager "$platform")
detect_missing
printf '🍱 ShellBento 安装计划\n🌿 版本：%s (%s)\n💻 平台：%s · 包管理器：%s\n📦 目标：%s\n🔗 来源：%s\n' "$channel" "$branch" "$platform" "$manager" "$target" "$repo"
if [ -n "$packages" ]; then
    printf '🧩 缺少的依赖：%s\n' "${packages# }"
else
    printf '🧩 基础依赖已齐，不调用包管理器。\n'
fi
if [ "$apply" -eq 0 ]; then
    printf '%s👀 仅预览，未联网、未写入。确认后添加 --apply。%s\n' "$YELLOW" "$reset"
    if [ -n "$packages" ]; then printf '如需用现有软件源补依赖，请同时加 --install-deps。\n'; fi
    exit 0
fi
[ "$platform" != unsupported ] || { err 'Windows 原生环境请走 PowerShell 向导。'; exit 2; }
uid=$(id -u)
if [ "$uid" -eq 0 ] && { [ "$platform" != openwrt ] || [ "$router_root" -ne 1 ]; }; then
    err '请用普通用户运行；若 OpenWrt 只有 root，须明确加 --allow-openwrt-root。'
    exit 2
fi
if [ "$open" -eq 1 ] && { [ ! -t 0 ] || [ ! -t 1 ]; }; then
    err '--open 需要交互式终端；可移除此选项只安装。'; exit 2
fi
if [ -e "$target" ] || [ -L "$target" ]; then err "目标已存在，未覆盖：$target"; exit 1; fi
if [ -n "$packages" ]; then
    [ "$install_deps" -eq 1 ] || { err '未同意安装依赖，也未创建目标目录；可加 --install-deps 或先手动安装。'; exit 1; }
    if [ "$manager" = none ]; then err '未找到支持的包管理器，请手动补齐基础依赖。'; exit 1; fi
    printf '📦 使用 %s 和已有的软件源安装：%s\n' "$manager" "${packages# }"
    if [ -t 0 ] && [ -t 1 ]; then
        printf '确认安装这些依赖？[y/N] '
        IFS= read -r reply || reply=''
        case "$reply" in y|Y) ;; *) printf '已取消，未安装。\n'; exit 0 ;; esac
    fi
    apply_dependencies || { err '依赖安装未完成；请检查本机软件源、权限与可用空间。'; exit 1; }
    detect_missing
    [ -z "$packages" ] || { err "安装后仍缺少：${packages# }，未下载 ShellBento。"; exit 1; }
fi

parent_dir=${target%/*}
mkdir -p -- "${parent_dir:-/}"
# Reserve the target atomically instead of cloning into an arbitrary empty directory.
mkdir -m 700 -- "$target" || { err "无法独占创建目录：$target"; exit 1; }
if ! "$git_bin" -c core.hooksPath=/dev/null clone --depth 1 --branch "$branch" -- "$repo" "$target"; then
    err "检出失败；保留新建目录供检查：$target"; exit 1
fi
if [ ! -f "$target/shell_tools.sh" ] || [ -L "$target/shell_tools.sh" ]; then
    err '仓库没有预期的工具台文件；未运行任何工具。'; exit 1
fi
printf '%s✅ 工具台已检出。%s\n' "$GREEN" "$reset"
printf '▶️  打开菜单：bash '
print_quoted "$target/shell_tools.sh"
printf '\n'
if [ "$open" -eq 1 ]; then exec "$bash_bin" "$target/shell_tools.sh"; fi
