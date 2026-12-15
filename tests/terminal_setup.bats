#!/usr/bin/env bats

setup() {
    REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd -P)"
    TEST_HOME="$BATS_TEST_TMPDIR/home"
    TEST_BIN="$BATS_TEST_TMPDIR/bin"
    mkdir -p "$TEST_HOME" "$TEST_BIN"
    printf 'export BEFORE=1\n' > "$TEST_HOME/.zshrc"
    printf '#!/bin/sh\nexit 0\n' > "$TEST_BIN/zsh"
    cp "$TEST_BIN/zsh" "$TEST_BIN/starship"
    for cmd in brew sudo winget apt-get dnf pacman; do
        printf '#!/bin/sh\nprintf "unexpected installer: %%s\\n" "$0" >&2\nexit 84\n' > "$TEST_BIN/$cmd"
    done
    cat > "$TEST_BIN/git" <<'SH'
#!/bin/sh
[ "$1 $2 $3 $4" = "clone --depth 1 --" ] || exit 85
mkdir -p "$6" || exit 86
case "$5" in
    */ohmyzsh.git) touch "$6/oh-my-zsh.sh" ;;
    */zsh-autosuggestions.git) touch "$6/zsh-autosuggestions.plugin.zsh" ;;
    */zsh-syntax-highlighting.git) touch "$6/zsh-syntax-highlighting.plugin.zsh" ;;
    *) exit 87 ;;
esac
SH
    chmod +x "$TEST_BIN"/*
}

@test "new machine choices through the toolbox only preview without apply" {
    run env -u ZDOTDIR HOME="$TEST_HOME" PATH="$TEST_BIN:$PATH" "$REPO_ROOT/shell_tools.sh" --setup-terminal --fastfetch --pokemonsay --oh-my-zsh --starship
    [ "$status" -eq 0 ]
    [[ "$output" == *Fastfetch* && "$output" == *Pokemonsay* && "$output" == *Starship* ]]
    [[ "$output" == *"仅预览"* ]]
    [ "$(cat "$TEST_HOME/.zshrc")" = "export BEFORE=1" ]
    [ ! -e "$TEST_HOME/.oh-my-zsh" ]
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
    grep -Fxq '        ZSH_THEME=""' "$TEST_HOME/.shell-tools-terminal/10-oh-my-zsh.zsh"
    grep -Fq 'eval "$(starship init zsh)"' "$TEST_HOME/.shell-tools-terminal/90-starship.zsh"
    backups=("$TEST_HOME"/.zshrc.shell-tools-backup.*)
    [ "${#backups[@]}" -eq 1 ]
    [ "$(cat "${backups[0]}")" = "export BEFORE=1" ]
}

@test "existing prompt is preserved and no managed prompt is created" {
    [ "$EUID" -ne 0 ] || skip 'the wizard intentionally rejects root'
    printf 'PROMPT="mine> "\n' > "$TEST_HOME/.zshrc"
    run env -u ZDOTDIR -u STARSHIP_CONFIG HOME="$TEST_HOME" PATH="$TEST_BIN:$PATH" bash "$REPO_ROOT/lib/terminal_setup.sh" --oh-my-zsh --starship --apply
    [ "$status" -ne 0 ]
    [[ "$output" == *"检测到已有提示符"* ]]
    [ "$(cat "$TEST_HOME/.zshrc")" = 'PROMPT="mine> "' ]
    [ ! -e "$TEST_HOME/.oh-my-zsh" ]
}
