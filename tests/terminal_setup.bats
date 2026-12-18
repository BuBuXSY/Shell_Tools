#!/usr/bin/env bats

setup() {
    REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd -P)"
    TEST_HOME="$BATS_TEST_TMPDIR/home"
    TEST_BIN="$BATS_TEST_TMPDIR/bin"
    REAL_ZSH=$(command -v zsh || true)
    mkdir -p "$TEST_HOME" "$TEST_BIN"
    printf 'export BEFORE=1\n' > "$TEST_HOME/.zshrc"
    printf '#!/bin/sh\nexit 0\n' > "$TEST_BIN/zsh"
    cp "$TEST_BIN/zsh" "$TEST_BIN/starship"
    for cmd in brew sudo winget apt-get dnf pacman; do
        printf '#!/bin/sh\nprintf "unexpected installer: %%s\\n" "$0" >&2\nexit 84\n' > "$TEST_BIN/$cmd"
    done
    cat > "$TEST_BIN/git" <<'SH'
#!/bin/sh
[ "$1" = "-C" ] || exit 85
root=$2
shift 2
case "$1" in
    init) [ "$2 $3" = "--quiet --template=" ] ;;
    fetch)
        [ "$2 $3 $4 $5 $6" = "--quiet --depth 1 --no-tags --" ] || exit 86
        printf '%s\n' "$7" > "$root/.fixture-url"
        printf '%s\n' "${BENTO_FAKE_REV:-$8}" > "$root/.fixture-rev"
        printf '%s\n' "$7" >> "$HOME/git.trace"
        ;;
    rev-parse) cat "$root/.fixture-rev" ;;
    -c)
        [ "$2 $3 $4 $5 $6" = "core.hooksPath=/dev/null checkout --quiet --detach FETCH_HEAD" ] || exit 87
        case "$(cat "$root/.fixture-url")" in
            https://github.com/ohmyzsh/ohmyzsh.git)
                cat > "$root/oh-my-zsh.sh" <<'ZSH'
print -r -- "omz:$ZSH_THEME:${plugins[*]}:${fpath[1]}" >> "$HOME/startup.trace"
ZSH
                ;;
            https://github.com/zsh-users/zsh-autosuggestions.git) touch "$root/zsh-autosuggestions.plugin.zsh" ;;
            https://github.com/zsh-users/zsh-completions.git) touch "$root/README.md"; mkdir "$root/src" ;;
            https://github.com/zsh-users/zsh-syntax-highlighting.git)
                cat > "$root/zsh-syntax-highlighting.plugin.zsh" <<'ZSH'
print -r -- highlighting >> "$HOME/startup.trace"
ZSH
                ;;
            https://github.com/romkatv/powerlevel10k.git) touch "$root/powerlevel10k.zsh-theme" ;;
            *) exit 88 ;;
        esac ;;
    *) exit 89 ;;
esac
SH
    cat > "$TEST_BIN/starship" <<'SH'
#!/bin/sh
[ "$1 $2" = "init zsh" ] || exit 88
printf '%s\n' 'print -r -- starship >> "$HOME/startup.trace"'
SH
    cp "$TEST_BIN/zsh" "$TEST_BIN/fzf"
    chmod +x "$TEST_BIN"/*
}

@test "new machine choices through the toolbox only preview without apply" {
    run env -u ZDOTDIR HOME="$TEST_HOME" PATH="$TEST_BIN:$PATH" "$REPO_ROOT/shell_tools.sh" --setup-terminal --fastfetch --pokemonsay --oh-my-zsh --starship
    [ "$status" -eq 0 ]
    [[ "$output" == *Fastfetch* && "$output" == *Pokemonsay* && "$output" == *Starship* ]]
    [[ "$output" == *"仅预览"* ]]
    [ "$(cat "$TEST_HOME/.zshrc")" = "export BEFORE=1" ]
    [ ! -e "$TEST_HOME/.oh-my-zsh" ]
    run env -u ZDOTDIR HOME="$TEST_HOME" PATH="$TEST_BIN:$PATH" "$REPO_ROOT/shell_tools.sh" --setup-terminal --zsh-plugins --powerlevel10k --plan
    [ "$status" -eq 0 ]
    [[ "$output" == *Powerlevel10k* && "$output" == *zsh-completions* && "$output" == *"仅预览"* ]]
    run env -u ZDOTDIR HOME="$TEST_HOME" PATH="$TEST_BIN:$PATH" "$REPO_ROOT/shell_tools.sh" --setup-terminal --zsh-plugins --plan --apply
    [ "$status" -eq 2 ]
    [ ! -e "$TEST_HOME/git.trace" ]
    run "$REPO_ROOT/shell_tools.sh" --setup-terminal --apply
    [ "$status" -eq 2 ]
}

@test "explicit selection backs up zshrc, does not stack themes, and is idempotent" {
    [ "$EUID" -ne 0 ] || skip 'the wizard intentionally rejects root'
    for attempt in 1 2; do
        run env -u ZDOTDIR -u STARSHIP_CONFIG HOME="$TEST_HOME" XDG_CONFIG_HOME="$TEST_HOME/.config" PATH="$TEST_BIN:$PATH" bash "$REPO_ROOT/lib/terminal_setup.sh" --oh-my-zsh --starship --apply
        [ "$status" -eq 0 ]
    done
    [ "$(grep -c '^# Shell_Tools terminal setup$' "$TEST_HOME/.zshrc")" -eq 1 ]
    grep -Fxq 'export BEFORE=1' "$TEST_HOME/.zshrc"
    grep -Eq '^[[:space:]]+ZSH_THEME=""$' "$TEST_HOME/.shell-tools-terminal/10-oh-my-zsh.zsh"
    grep -Fq 'eval "$(starship init zsh)"' "$TEST_HOME/.shell-tools-terminal/90-starship.zsh"
    backups=("$TEST_HOME"/.zshrc.shell-tools-backup.*)
    [ "${#backups[@]}" -eq 1 ]
    [ "$(wc -l < "$TEST_HOME/git.trace")" -eq 1 ]
    [ "$(cat "${backups[0]}")" = "export BEFORE=1" ]
}

@test "existing prompt is preserved and no managed prompt is created" {
    [ "$EUID" -ne 0 ] || skip 'the wizard intentionally rejects root'
    printf '# Shell_Tools terminal setup\nPROMPT="mine> "\n' > "$TEST_HOME/.zshrc"
    run env -u ZDOTDIR -u STARSHIP_CONFIG HOME="$TEST_HOME" PATH="$TEST_BIN:$PATH" bash "$REPO_ROOT/lib/terminal_setup.sh" --oh-my-zsh --starship --apply
    [ "$status" -ne 0 ]
    [[ "$output" == *"检测到已有提示符"* ]]
    [ "$(tail -1 "$TEST_HOME/.zshrc")" = 'PROMPT="mine> "' ]
    [ ! -e "$TEST_HOME/.oh-my-zsh" ]
}

@test "selected plugins and Starship load once in the right order only on shell startup" {
    [ "$EUID" -ne 0 ] || skip 'the wizard intentionally rejects root'
    [ -n "$REAL_ZSH" ] || skip 'real Zsh is needed to test startup order'
    for attempt in 1 2; do
        run env -u ZDOTDIR -u STARSHIP_CONFIG HOME="$TEST_HOME" XDG_CONFIG_HOME="$TEST_HOME/.config" PATH="$TEST_BIN:$PATH" "$REPO_ROOT/shell_tools.sh" --setup-terminal --zsh-plugins --starship --fzf --apply
        [ "$status" -eq 0 ]
    done
    [ ! -e "$TEST_HOME/startup.trace" ]
    [ "$(wc -l < "$TEST_HOME/git.trace")" -eq 4 ]
    [ "$(grep -c '^# ShellBento syntax highlighting' "$TEST_HOME/.zshrc")" -eq 1 ]
    run env -u ZDOTDIR HOME="$TEST_HOME" PATH="$TEST_BIN:$PATH" "$REAL_ZSH" -f -c 'source "$HOME/.zshrc"'
    [ "$status" -eq 0 ]
    expected=$(printf 'omz::git extract cp command-not-found zsh-autosuggestions:%s/.oh-my-zsh/custom/plugins/zsh-completions/src\nstarship\nhighlighting' "$TEST_HOME")
    [ "$(cat "$TEST_HOME/startup.trace")" = "$expected" ]
}

@test "Powerlevel10k uses existing theme config and cannot stack with Starship" {
    [ "$EUID" -ne 0 ] || skip 'the wizard intentionally rejects root'
    [ -n "$REAL_ZSH" ] || skip 'real Zsh is needed to test startup order'
    printf '%s\n' 'print -r -- local-p10k >> "$HOME/startup.trace"' > "$TEST_HOME/.p10k.zsh"
    run env -u ZDOTDIR HOME="$TEST_HOME" PATH="$TEST_BIN:$PATH" bash "$REPO_ROOT/lib/terminal_setup.sh" --powerlevel10k --starship --apply
    [ "$status" -eq 2 ]
    [ ! -e "$TEST_HOME/.oh-my-zsh" ]
    run env -u ZDOTDIR HOME="$TEST_HOME" PATH="$TEST_BIN:$PATH" bash "$REPO_ROOT/lib/terminal_setup.sh" --powerlevel10k --apply
    [ "$status" -eq 0 ]
    [ ! -e "$TEST_HOME/startup.trace" ]
    [ ! -e "$TEST_HOME/.shell-tools-terminal/90-starship.zsh" ]
    run env -u ZDOTDIR HOME="$TEST_HOME" PATH="$TEST_BIN:$PATH" "$REAL_ZSH" -f -c 'source "$HOME/.zshrc"'
    [ "$status" -eq 0 ]
    grep -q '^omz:powerlevel10k/powerlevel10k:git extract:' "$TEST_HOME/startup.trace"
    grep -q '^local-p10k$' "$TEST_HOME/startup.trace"
    run env -u ZDOTDIR HOME="$TEST_HOME" PATH="$TEST_BIN:$PATH" bash "$REPO_ROOT/lib/terminal_setup.sh" --starship --apply
    [ "$status" -eq 2 ]
    [ ! -e "$TEST_HOME/.shell-tools-terminal/90-starship.zsh" ]
}

@test "preserve custom managed profile and manual compinit before any download" {
    [ "$EUID" -ne 0 ] || skip 'the wizard intentionally rejects root'
    mkdir "$TEST_HOME/.shell-tools-terminal"
    printf '# locally maintained\n' > "$TEST_HOME/.shell-tools-terminal/10-oh-my-zsh.zsh"
    run env -u ZDOTDIR HOME="$TEST_HOME" PATH="$TEST_BIN:$PATH" bash "$REPO_ROOT/lib/terminal_setup.sh" --zsh-plugins --apply
    [ "$status" -eq 2 ]
    [ "$(cat "$TEST_HOME/.shell-tools-terminal/10-oh-my-zsh.zsh")" = '# locally maintained' ]
    [ ! -e "$TEST_HOME/git.trace" ]
    rm "$TEST_HOME/.shell-tools-terminal/10-oh-my-zsh.zsh"
    printf 'autoload -Uz compinit\ncompinit\n' > "$TEST_HOME/.zshrc"
    run env -u ZDOTDIR HOME="$TEST_HOME" PATH="$TEST_BIN:$PATH" bash "$REPO_ROOT/lib/terminal_setup.sh" --zsh-plugins --apply
    [ "$status" -ne 0 ]
    [[ "$output" == *"检测到已有 compinit"* ]]
    [ "$(tail -1 "$TEST_HOME/.zshrc")" = compinit ]
    [ ! -e "$TEST_HOME/git.trace" ]
}

@test "an unexpected fetched revision neither installs nor changes zshrc" {
    [ "$EUID" -ne 0 ] || skip 'the wizard intentionally rejects root'
    run env -u ZDOTDIR HOME="$TEST_HOME" BENTO_FAKE_REV=wrong PATH="$TEST_BIN:$PATH" bash "$REPO_ROOT/lib/terminal_setup.sh" --zsh-plugins --apply
    [ "$status" -ne 0 ]
    [ ! -e "$TEST_HOME/.oh-my-zsh" ]
    [ "$(cat "$TEST_HOME/.zshrc")" = "export BEFORE=1" ]
    run compgen -G "$TEST_HOME/.oh-my-zsh.shellbento.*"
    [ "$status" -ne 0 ]
}

@test "existing generated v1 profile is backed up before migration" {
    [ "$EUID" -ne 0 ] || skip 'the wizard intentionally rejects root'
    dir="$TEST_HOME/.shell-tools-terminal"
    mkdir -p "$dir"
    cat > "$dir/10-oh-my-zsh.zsh" <<'ZSH'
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
    cp "$dir/10-oh-my-zsh.zsh" "$TEST_HOME/original"
    cat >> "$TEST_HOME/.zshrc" <<'ZSH'
# Shell_Tools terminal setup
source "${ZDOTDIR:-$HOME}/.shell-tools-terminal/10-oh-my-zsh.zsh"
ZSH
    run env -u ZDOTDIR HOME="$TEST_HOME" PATH="$TEST_BIN:$PATH" bash "$REPO_ROOT/lib/terminal_setup.sh" --zsh-plugins --apply
    [ "$status" -eq 0 ]
    backups=("$dir"/10-oh-my-zsh.zsh.shell-tools-backup.*)
    [ "${#backups[@]}" -eq 1 ]
    cmp -s "${backups[0]}" "$TEST_HOME/original"
    grep -Fq '# ShellBento managed Oh My Zsh profile (v2)' "$dir/10-oh-my-zsh.zsh"
    grep -Fxq '# ShellBento syntax highlighting (keep this last)' "$TEST_HOME/.zshrc"
}
