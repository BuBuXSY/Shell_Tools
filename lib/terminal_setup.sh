#!/usr/bin/env bash
# ShellBento optional terminal setup. Keep historical profile markers for upgrade compatibility. No remote installer is executed by this script.
set -euo pipefail

usage() {
    cat <<'HELP'
🍱 ShellBento · 新机终端向导（支持 Homebrew、APT、DNF/YUM、Pacman、Zypper、APK）
  ./shell_tools.sh --setup-terminal
  ./shell_tools.sh --setup-terminal [--fastfetch] [--pokemonsay] [--oh-my-zsh] [--zsh-plugins] [--fzf] [--starship|--powerlevel10k] [--plan|--apply]
  --zsh-plugins / --powerlevel10k 会同时选择 Oh My Zsh；--fzf 只安装命令。
--plan 或不加 --apply 的显式选项只显示计划。不自动改默认 shell，也不自动启动欢迎动画。
HELP
}
has() { command -v "$1" >/dev/null 2>&1; }
warn() { printf '⚠️  %s\n' "$*" >&2; }
ask() {
    local answer
    read -r -p "$1 [y/N] " answer || return 1
    [[ "$answer" == y || "$answer" == Y ]]
}
select_manager() {
    case "$(uname -s)" in
        Darwin) has brew && printf 'brew\n' || printf 'none\n' ;;
        Linux)
            if [[ -f /etc/openwrt_release ]] || grep -Eq '^ID=("openwrt"|openwrt)$' /etc/os-release 2>/dev/null; then
                printf 'unsupported\n'
            elif has apt-get; then printf 'apt\n'
            elif has dnf; then printf 'dnf\n'
            elif has yum; then printf 'yum\n'
            elif has pacman; then printf 'pacman\n'
            elif has zypper; then printf 'zypper\n'
            elif has apk; then printf 'apk\n'
            else printf 'none\n'; fi ;;
        *) printf 'unsupported\n' ;;
    esac
}

install_pkg() {
    local bin=$1 pkg=$2
    has "$bin" && { printf '已存在：%s\n' "$bin"; return 0; }
    case "$manager" in
        brew)
            if brew list --versions "$pkg" >/dev/null 2>&1; then
                warn "已安装但命令未在 PATH：$pkg"; return 1
            fi
            HOMEBREW_NO_AUTO_UPDATE=1 brew install "$pkg" ;;
        apt)
            if ! apt-cache show -- "$pkg" >/dev/null 2>&1; then
                warn "APT 未找到 ${pkg}。先刷新软件包索引或按项目官方说明安装，向导不会添加第三方仓库。"
                return 1
            fi
            sudo apt-get install -- "$pkg" ;;
        dnf) sudo dnf install -- "$pkg" ;;
        yum) sudo yum install -- "$pkg" ;;
        pacman) sudo pacman -S --needed -- "$pkg" ;;
        zypper) sudo zypper install -- "$pkg" ;;
        apk) sudo apk add -- "$pkg" ;;
        *) warn "无法为 ${pkg} 检测到支持的包管理器，请先用官方说明手动安装。"; return 1 ;;
    esac
}

clone_once() {
    local url=$1 dir=$2 expected=$3
    if [[ -L "$dir" ]]; then warn "不跟随符号链接：$dir"; return 1; fi
    if [[ -f "$dir/$expected" ]]; then printf '保留现有组件：%s\n' "$dir"; return 0; fi
    if [[ -e "$dir" ]]; then warn "目录已存在但不是预期的组件：$dir"; return 1; fi
    git clone --depth 1 -- "$url" "$dir"
}

safe_config_root() {
    local parent=$1
    [[ ! -L "$parent" && ( ! -e "$parent" || -d "$parent" ) ]] || {
        warn "不写入符号链接或非目录：$parent"; return 1;
    }
    mkdir -p -- "$parent"
}

create_once() {
    local file=$1
    if [[ -L "$file" || ( -e "$file" && ! -f "$file" ) ]]; then
        warn "不接管已有的特殊文件：$file"; return 1
    fi
    if [[ -f "$file" ]]; then printf '保留现有文件：%s\n' "$file"; return 0; fi
    (set -C; cat > "$file")
}

prepare_zsh() {
    local zr="${ZDOTDIR:-$HOME}/.zshrc"
    [[ ! -L "$zr" && ( ! -e "$zr" || -f "$zr" ) ]] || { warn "不改写特殊文件 $zr"; return 1; }
    if (( omz )) && [[ -f "$zr" ]] && grep -Eq '(^[[:space:]]*|;[[:space:]]*)compinit([[:space:];]|$)' "$zr"; then
        warn "检测到已有 compinit，保留 ${zr}；请先手动统一补全初始化。"
        return 1
    fi
    if [[ -f "$zr" ]] && grep -Eq '^[^#]*(oh-my-zsh\.sh|starship[[:space:]]+init|(ZSH_THEME|PROMPT|RPROMPT)=|powerlevel10k|promptinit)' "$zr"; then
        warn "检测到已有提示符或 Oh My Zsh 配置，保留 ${zr}；请手动接入所选组件。"
        return 1
    fi
}

# GitHub commit pins; installed components are never pulled or replaced.
clone_pinned_once() {
    local url=$1 revision=$2 dir=$3 expected=$4 temp
    if [[ -L "$dir" ]]; then warn "不跟随符号链接：$dir"; return 1; fi
    if [[ -f "$dir/$expected" && ! -L "$dir/$expected" ]]; then
        printf '保留现有组件：%s\n' "$dir"
        return 0
    fi
    if [[ -e "$dir" ]]; then warn "目录已存在但不是预期的组件：$dir"; return 1; fi
    temp=$(mktemp -d "${dir}.shellbento.XXXXXX") || return 1
    if git -C "$temp" init --quiet --template= &&
        git -C "$temp" fetch --quiet --depth 1 --no-tags -- "$url" "$revision" &&
        [[ "$(git -C "$temp" rev-parse --verify FETCH_HEAD)" == "$revision" ]] &&
        git -C "$temp" -c core.hooksPath=/dev/null checkout --quiet --detach FETCH_HEAD &&
        [[ -f "$temp/$expected" && ! -L "$temp/$expected" && ! -e "$dir" && ! -L "$dir" ]] &&
        mv -- "$temp" "$dir"; then
        return 0
    fi
    rm -rf -- "$temp"
    warn "未能安装固定版本的组件；未覆盖已有目录：$dir"
    return 1
}

legacy_omz_profile() {
    cat <<'ZSH'
if [[ -r "$HOME/.oh-my-zsh/oh-my-zsh.sh" ]]; then
    export ZSH="$HOME/.oh-my-zsh"
    ZSH_CUSTOM="$ZSH/custom"
    ZSH_THEME=robbyrussell
    if [[ -r "${ZDOTDIR:-$HOME}/.shell-tools-terminal/90-starship.zsh" ]] && command -v starship >/dev/null; then
        ZSH_THEME=""
    fi
    zstyle ':omz:update' mode disabled
    plugins=(git extract zsh-autosuggestions zsh-syntax-highlighting)
    source "$ZSH/oh-my-zsh.sh"
fi
ZSH
}

managed_omz_profile() {
    cat <<'ZSH'
# ShellBento managed Oh My Zsh profile (v2)
if [[ -r "$HOME/.oh-my-zsh/oh-my-zsh.sh" ]]; then
    export ZSH="$HOME/.oh-my-zsh"
    ZSH_CUSTOM="$ZSH/custom"
    ZSH_THEME=robbyrussell
    if [[ -f "${ZDOTDIR:-$HOME}/.shell-tools-terminal/enable-powerlevel10k" &&
          -r "$ZSH_CUSTOM/themes/powerlevel10k/powerlevel10k.zsh-theme" ]]; then
        ZSH_THEME="powerlevel10k/powerlevel10k"
    elif [[ -r "${ZDOTDIR:-$HOME}/.shell-tools-terminal/90-starship.zsh" ]] && command -v starship >/dev/null; then
        ZSH_THEME=""
    fi
    zstyle ':omz:update' mode disabled
    plugins=(git extract)
    if [[ -f "${ZDOTDIR:-$HOME}/.shell-tools-terminal/enable-zsh-plugins" ]]; then
        plugins+=(cp command-not-found)
        # Expose completion definitions before OMZ invokes its single compinit.
        if [[ -d "$ZSH_CUSTOM/plugins/zsh-completions/src" ]]; then
            typeset -U fpath
            fpath=("$ZSH_CUSTOM/plugins/zsh-completions/src" "${fpath[@]}")
        fi
    fi
    if [[ ( -f "${ZDOTDIR:-$HOME}/.shell-tools-terminal/enable-zsh-plugins" ||
            -f "${ZDOTDIR:-$HOME}/.shell-tools-terminal/preserve-legacy-zsh-plugins" ) &&
          -r "$ZSH_CUSTOM/plugins/zsh-autosuggestions/zsh-autosuggestions.plugin.zsh" ]]; then
        plugins+=(zsh-autosuggestions)
    fi
    source "$ZSH/oh-my-zsh.sh"
    if [[ "$ZSH_THEME" == powerlevel10k/powerlevel10k && -r "${ZDOTDIR:-$HOME}/.p10k.zsh" ]]; then
        source "${ZDOTDIR:-$HOME}/.p10k.zsh"
    fi
fi
ZSH
}

highlight_tail() {
    cat <<'ZSH'

# ShellBento syntax highlighting (keep this last)
if [[ "${ZSH:-}" == "$HOME/.oh-my-zsh" &&
      ( -f "${ZDOTDIR:-$HOME}/.shell-tools-terminal/enable-zsh-plugins" ||
        -f "${ZDOTDIR:-$HOME}/.shell-tools-terminal/preserve-legacy-zsh-plugins" ) &&
      -r "$ZSH/custom/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.plugin.zsh" ]]; then
    source "$ZSH/custom/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.plugin.zsh"
fi
ZSH
}

check_theme_selection() {
    local dir="${ZDOTDIR:-$HOME}/.shell-tools-terminal"
    if (( star && p10k )) ||
       { (( star )) && [[ -e "$dir/enable-powerlevel10k" || -L "$dir/enable-powerlevel10k" ]]; } ||
       { (( p10k )) && [[ -e "$dir/90-starship.zsh" || -L "$dir/90-starship.zsh" ]]; }; then
        warn 'Starship 和 Powerlevel10k 不能同时启用；保留现有提示符。'
        return 1
    fi
    if (( extras || p10k || star )) && [[ -e "$dir/10-oh-my-zsh.zsh" || -L "$dir/10-oh-my-zsh.zsh" ]]; then
        if [[ -L "$dir" || -L "$dir/10-oh-my-zsh.zsh" || ! -f "$dir/10-oh-my-zsh.zsh" ]] ||
           { ! cmp -s "$dir/10-oh-my-zsh.zsh" <(managed_omz_profile) &&
             ! cmp -s "$dir/10-oh-my-zsh.zsh" <(legacy_omz_profile); }; then
            warn "Oh My Zsh 配置已被自定义，保留并请手动接入：$dir/10-oh-my-zsh.zsh"
            return 1
        fi
    fi
}

backup_config_file() {
    local file=$1 backup
    backup=$(mktemp "${file}.shell-tools-backup.XXXXXX") || return 1
    cp -p -- "$file" "$backup" || return 1
    printf '已备份：%s\n' "$backup"
}

configure_zsh() {
    local zr="${ZDOTDIR:-$HOME}/.zshrc" dir="${ZDOTDIR:-$HOME}/.shell-tools-terminal" omzdir="$HOME/.oh-my-zsh" custom profile temp legacy=0 add_startup=0 add_tail=0
    prepare_zsh && check_theme_selection || return 1
    safe_config_root "$dir" || return 1
    if (( omz )); then
        clone_pinned_once https://github.com/ohmyzsh/ohmyzsh.git 00c141115932577ef6b619e18e9238bf3ffdb283 "$omzdir" oh-my-zsh.sh || return 1
        custom="$omzdir/custom"
        safe_config_root "$custom" || return 1
        profile="$dir/10-oh-my-zsh.zsh"
        if (( extras || p10k )) && [[ -f "$profile" ]] && cmp -s "$profile" <(legacy_omz_profile); then
            legacy=1
        fi
        if (( extras )); then
            safe_config_root "$custom/plugins" || return 1
            clone_pinned_once https://github.com/zsh-users/zsh-autosuggestions.git e52ee8ca55bcc56a17c828767a3f98f22a68d4eb "$custom/plugins/zsh-autosuggestions" zsh-autosuggestions.plugin.zsh || return 1
            clone_pinned_once https://github.com/zsh-users/zsh-completions.git 67921bc12502c1e7b0f156533fbac2cb51f6943d "$custom/plugins/zsh-completions" README.md || return 1
            [[ -d "$custom/plugins/zsh-completions/src" ]] || { warn 'zsh-completions 缺少 src 补全目录'; return 1; }
            clone_pinned_once https://github.com/zsh-users/zsh-syntax-highlighting.git db085e4661f6aafd24e5acb5b2e17e4dd5dddf3e "$custom/plugins/zsh-syntax-highlighting" zsh-syntax-highlighting.plugin.zsh || return 1
            create_once "$dir/enable-zsh-plugins" </dev/null || return 1
        elif (( legacy )); then
            create_once "$dir/preserve-legacy-zsh-plugins" </dev/null || return 1
        fi
        if (( p10k )); then
            safe_config_root "$custom/themes" || return 1
            clone_pinned_once https://github.com/romkatv/powerlevel10k.git 35833ea15f14b71dbcebc7e54c104d8d56ca5268 "$custom/themes/powerlevel10k" powerlevel10k.zsh-theme || return 1
            create_once "$dir/enable-powerlevel10k" </dev/null || return 1
        fi
        if (( legacy )); then
            backup_config_file "$profile" || return 1
            temp=$(mktemp "${profile}.shellbento.XXXXXX") || return 1
            if ! managed_omz_profile >"$temp" || ! mv -- "$temp" "$profile"; then
                rm -f -- "$temp"
                return 1
            fi
        else
            create_once "$profile" < <(managed_omz_profile) || return 1
        fi
    fi
    if (( star )); then
        create_once "$dir/90-starship.zsh" <<'ZSH' || return 1
if command -v starship >/dev/null; then
    eval "$(starship init zsh)"
fi
ZSH
        local config="${XDG_CONFIG_HOME:-$HOME/.config}"
        if [[ "${STARSHIP_CONFIG:-}" ]]; then
            printf '保留 STARSHIP_CONFIG 指定的主题：%s\n' "$STARSHIP_CONFIG"
        else
            safe_config_root "$config" || return 1
            create_once "$config/starship.toml" <<'TOML' || return 1
add_newline = false
format = "$directory$git_branch$git_status$cmd_duration$character"

[directory]
truncation_length = 3

[cmd_duration]
min_time = 1000
TOML
        fi
    fi
    if [[ ! -f "$zr" ]] || ! grep -Fxq '# Shell_Tools terminal setup' "$zr"; then add_startup=1; fi
    if { (( extras || legacy )) || [[ -f "$dir/preserve-legacy-zsh-plugins" ]]; } &&
       { [[ ! -f "$zr" ]] || ! grep -Fxq '# ShellBento syntax highlighting (keep this last)' "$zr"; }; then add_tail=1; fi
    if (( add_startup || add_tail )) && [[ -f "$zr" ]]; then backup_config_file "$zr" || return 1; fi
    if (( add_startup )); then
        cat >> "$zr" <<'ZSH' || return 1

# Shell_Tools terminal setup
if [[ -r "${ZDOTDIR:-$HOME}/.shell-tools-terminal/10-oh-my-zsh.zsh" ]]; then
    source "${ZDOTDIR:-$HOME}/.shell-tools-terminal/10-oh-my-zsh.zsh"
fi
if [[ -r "${ZDOTDIR:-$HOME}/.shell-tools-terminal/90-starship.zsh" ]]; then
    source "${ZDOTDIR:-$HOME}/.shell-tools-terminal/90-starship.zsh"
fi
ZSH
    fi
    if (( add_tail )); then highlight_tail >>"$zr" || return 1; fi
    printf '下次打开 Zsh 生效；当前终端可自己运行 zsh。\n'
}

setup_pokemon() {
    has pokemonsay && { printf '已存在：pokemonsay\n'; return 0; }
    install_pkg cowsay cowsay || return 1
    if ! has cowsay && [[ ! -x /usr/games/cowsay ]]; then
        warn '已尝试安装 cowsay，但未找到命令；把它加入 PATH 后再重试。'; return 1
    fi
    install_pkg git git || return 1
    if [[ "$manager" == brew ]]; then install_pkg gshuf coreutils || return 1
    else install_pkg shuf coreutils || return 1; fi
    local root="$HOME/.shell-tools-pokemon" bin="$HOME/.local/bin"
    if [[ "$root" =~ [[:space:]] ]]; then
        warn '上游脚本不支持含空格的安装路径；本机请按项目说明手动安装。'; return 1
    fi
    safe_config_root "$HOME/.local" && safe_config_root "$bin" || return 1
    if [[ -L "$bin/pokemonsay" || -e "$bin/pokemonsay" ]]; then
        warn "保留已有的启动文件：$bin/pokemonsay"
        return 1
    fi
    clone_once https://github.com/possatti/pokemonsay.git "$root" pokemonsay.sh || return 1
    create_once "$bin/pokemonsay" <<'SH' || return 1
#!/bin/sh
PATH="$PATH:/usr/games"
if ! command -v shuf >/dev/null 2>&1 && command -v brew >/dev/null 2>&1; then
    prefix=$(brew --prefix coreutils) || exit 1
    PATH="$prefix/libexec/gnubin:$PATH"
fi
export PATH
cd "$HOME/.shell-tools-pokemon" || exit 1
exec sh ./pokemonsay.sh "$@"
SH
    if [[ ! -x "$bin/pokemonsay" ]]; then chmod u+x -- "$bin/pokemonsay" || return 1; fi
    printf 'Pokemonsay：%s/pokemonsay（如未在 PATH 中，可用完整路径）\n' "$bin"
}

fast=0 poke=0 omz=0 extras=0 fzf=0 star=0 p10k=0 plan=0 apply=0 interactive=0 explicit=0
if [[ $# -eq 0 && -t 0 && -t 1 ]]; then
    interactive=1
    ask '📊 安装 Fastfetch？' && fast=1
    ask '🎮 安装 Pokemonsay？' && poke=1
    if ask '⚙️  安装 Oh My Zsh？'; then
        omz=1
        ask '🧩 安装并启用精选 Oh My Zsh 插件？' && extras=1
    fi
    ask '🔎 安装 fzf 模糊搜索命令？' && fzf=1
    if ask '🚀 安装 Starship 提示符？'; then star=1
    elif (( omz )) && ask '🎨 安装 Powerlevel10k 提示符？'; then p10k=1
    fi
fi
while (( $# )); do
    case "$1" in
        --fastfetch) fast=1; explicit=1 ;;
        --pokemonsay) poke=1; explicit=1 ;;
        --oh-my-zsh) omz=1; explicit=1 ;;
        --zsh-plugins) omz=1; extras=1; explicit=1 ;;
        --fzf) fzf=1; explicit=1 ;;
        --powerlevel10k) omz=1; p10k=1; explicit=1 ;;
        --starship) star=1; explicit=1 ;;
        --plan) plan=1 ;;
        --apply) apply=1 ;;
        --help|-h) usage; exit 0 ;;
        *) warn "未知参数：$1"; usage >&2; exit 2 ;;
    esac
    shift
done
if (( plan && apply )); then warn '--plan 和 --apply 不能同时使用'; exit 2; fi
if (( apply && ! explicit )); then warn '--apply 需要明确选中至少一项'; exit 2; fi
if (( ! fast && ! poke && ! omz && ! star && ! fzf )); then usage; exit 0; fi
check_theme_selection || exit 2
manager=$(select_manager)
printf '🍱 ShellBento · 安装计划（包管理器：%s）\n' "$manager"
if (( fast )); then printf '%s\n' '· Fastfetch：仅安装，默认不加入开机欢迎输出'; fi
if (( poke )); then printf '%s\n' '· Pokemonsay：possatti/pokemonsay + cowsay/coreutils；仅手动运行'; fi
if (( omz )); then printf '%s\n' '· Oh My Zsh：git / extract；不另选提示符时使用 robbyrussell'; fi
if (( extras )); then printf '%s\n' '· 精选插件：cp / command-not-found / zsh-autosuggestions / zsh-completions / zsh-syntax-highlighting'; fi
if (( fzf )); then printf '%s\n' '· fzf：仅安装命令，不注入快捷键或补全'; fi
if (( p10k )); then printf '%s\n' '· Powerlevel10k：只由 Oh My Zsh 加载；保留已有 .p10k.zsh'; fi
if (( star )); then printf '%s\n' '· Starship：目录 / Git / 命令耗时提示符；同选时不叠加 OMZ 主题'; fi
if (( omz || star )); then printf '· 保留旧配置；必要时备份 %s/.zshrc 后接入，不修改默认 Shell。\n' "${ZDOTDIR:-$HOME}"; fi
if (( interactive )) && ask '✅ 确认按上面的计划应用？'; then apply=1; fi
if (( ! apply )); then printf '仅预览，未修改系统或配置。\n'; exit 0; fi
[[ "$manager" != unsupported ]] || { warn '不在 OpenWrt 或 Windows 原生 Bash 上引导安装；Windows 用 setup_terminal.ps1。'; exit 2; }
[[ "$EUID" -ne 0 ]] || { warn '请用普通用户运行，包管理器需要时才使用 sudo。'; exit 2; }
result=0
if (( fast )); then install_pkg fastfetch fastfetch || result=1; fi
if (( poke )); then setup_pokemon || result=1; fi
if (( fzf )); then install_pkg fzf fzf || result=1; fi
if (( omz || star )); then
    if prepare_zsh && install_pkg zsh zsh && { (( ! omz )) || install_pkg git git; } &&
        { (( ! star )) || install_pkg starship starship; }; then
        configure_zsh || result=1
    else
        result=1
    fi
fi
exit "$result"
