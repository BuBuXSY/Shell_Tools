#!/usr/bin/env bash
# 🍱 ShellBento 用户目录安装脚本
# 功能：预览或安装统一工具台；不安装系统软件、不写 shell 配置。
# By: BuBuXSY
# Version: 2026-12-15
set -euo pipefail

repo='https://github.com/BuBuXSY/ShellBento.git'
channel=stable
target=''
apply=0
open=0
GREEN='' RED='' YELLOW=''
if [[ -t 1 && -z "${NO_COLOR:-}" && "${TERM:-dumb}" != dumb ]]; then
    GREEN=$'\e[32m'; RED=$'\e[31m'; YELLOW=$'\e[33m'
fi
reset=$'\e[0m'
if [[ -z "$GREEN" ]]; then reset=''; fi

usage() {
    cat <<'HELP'
🍱 ShellBento · 统一安装入口
  bash install.sh [--channel stable|preview] [--dir /absolute/path] [--apply] [--open]

  默认          只显示计划；不下载仓库、不创建目录。
  --apply       将 Git 仓库检出到新目录；不覆盖现有文件。
  --open        与 --apply 搭配，安装后打开交互菜单。
  --dir         默认 ~/.local/share/ShellBento；指定绝对路径可换目录。
  --channel     stable = main；preview = PR #3 的 p0-p1-positioning。
  --help        显示帮助。

需要 Bash 和 Git。以普通用户运行；不需要 sudo。
Windows 原生 PowerShell 可直接 git clone 后使用 setup_terminal.ps1。
HELP
}

err() { printf '%s❌ %s%s\n' "$RED" "$1" "$reset" >&2; }

while (( $# )); do
    case "$1" in
        --channel)
            [[ $# -ge 2 ]] || { err '--channel 缺少值'; exit 2; }
            channel=$2; shift ;;
        --dir)
            [[ $# -ge 2 && "$2" == /* && "$2" != / ]] || { err '--dir 需要新的绝对路径'; exit 2; }
            target=${2%/}; shift ;;
        --apply) apply=1 ;;
        --open) open=1 ;;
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
if [[ -z "$target" ]]; then
    target="${HOME:?需要 HOME}/.local/share/ShellBento"
fi
case "$target/" in
    /*/../*|/*/./*|*//*|*[$'\r\n\t']*) err '请检查目录：不能包含相对路径段、重复斜线或控制字符。'; exit 2 ;;
esac
if (( open && ! apply )); then err '--open 必须搭配 --apply'; exit 2; fi

printf '🍱 ShellBento 安装计划\n🌿 版本：%s (%s)\n📦 目标：%s\n🔗 来源：%s\n' "$channel" "$branch" "$target" "$repo"
if (( ! apply )); then
    printf '%s👀 仅预览，未联网、未写入。确认后添加 --apply。%s\n' "$YELLOW" "$reset"
    exit 0
fi

case "$(uname -s)" in
    Linux|Darwin) ;;
    *) err '此入口需要 Linux、macOS、OpenWrt 的 Bash 或 WSL。Windows 原生请走 PowerShell。'; exit 2 ;;
esac
(( EUID != 0 )) || { err '请用普通用户运行安装入口'; exit 2; }
command -v git >/dev/null 2>&1 || { err '缺少 Git，请用系统包管理器安装 Git 后重试。'; exit 1; }
if (( open )) && [[ ! -t 0 || ! -t 1 ]]; then
    err '--open 需要交互式终端；可移除此选项只安装。'; exit 2
fi
if [[ -e "$target" || -L "$target" ]]; then
    err "目标已存在，未覆盖：$target"; exit 1
fi
mkdir -p -- "${target%/*}"
# Reserve the new directory atomically; never clone into someone else's empty directory.
mkdir -m 700 -- "$target" || { err "无法独占创建目录：$target"; exit 1; }
if ! git -c core.hooksPath=/dev/null clone --depth 1 --branch "$branch" -- "$repo" "$target"; then
    err "检出失败；为避免删掉现有文件，保留新建目录供检查：$target"; exit 1
fi
if [[ ! -f "$target/shell_tools.sh" || -L "$target/shell_tools.sh" ]]; then
    err '仓库没有预期的工具台文件；未运行任何工具。'; exit 1
fi
printf '%s✅ 已安装，只写入用户目录。%s\n' "$GREEN" "$reset"
printf '▶️  打开菜单：bash %q\n' "$target/shell_tools.sh"
if (( open )); then exec bash "$target/shell_tools.sh"; fi
