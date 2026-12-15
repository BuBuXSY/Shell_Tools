#!/usr/bin/env bats

setup() {
    repo="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd -P)"
    fake="$BATS_TEST_TMPDIR/bin"
    target="$BATS_TEST_TMPDIR/ShellBento target"
    mkdir -p "$fake"
    cat > "$fake/git" <<'SH'
#!/bin/sh
printf '%s\n' "$@" > "$SHELLBENTO_TEST_LOG"
for last do :; done
printf '#!/bin/sh\nexit 91\n' > "$last/shell_tools.sh"
SH
    chmod +x "$fake/git"
    export SHELLBENTO_TEST_LOG="$BATS_TEST_TMPDIR/git.log"
    export PATH="$fake:$PATH"
}

@test "installer preview is offline, does not write and lists the preview ref" {
    run "$repo/install.sh" --channel preview --dir "$target"
    [ "$status" -eq 0 ]
    [[ "$output" == *"p0-p1-positioning"* && "$output" == *"仅预览"* ]]
    [ ! -e "$target" ]
    [ ! -e "$SHELLBENTO_TEST_LOG" ]
}

@test "installer requires explicit apply before opening and rejects unsafe arguments" {
    run "$repo/install.sh" --open
    [ "$status" -eq 2 ]
    run "$repo/install.sh" --channel https://example.invalid
    [ "$status" -eq 2 ]
    run "$repo/install.sh" --dir "$BATS_TEST_TMPDIR/../other"
    [ "$status" -eq 2 ]
    [ ! -e "$SHELLBENTO_TEST_LOG" ]
}

@test "installer applies only to a new target and does not run the menu by default" {
    [ "$EUID" -ne 0 ] || skip 'installer intentionally rejects root'
    run "$repo/install.sh" --apply --channel preview --dir "$target"
    [ "$status" -eq 0 ]
    [ -f "$target/shell_tools.sh" ]
    grep -Fxq 'https://github.com/BuBuXSY/ShellBento.git' "$SHELLBENTO_TEST_LOG"
    grep -Fxq 'p0-p1-positioning' "$SHELLBENTO_TEST_LOG"
    printf 'preserve\n' > "$target/shell_tools.sh"
    run "$repo/install.sh" --apply --dir "$target"
    [ "$status" -eq 1 ]
    [ "$(cat "$target/shell_tools.sh")" = preserve ]
}

fake_dependency_path() {
    toolbin="$BATS_TEST_TMPDIR/system-bin"
    mkdir -p "$toolbin"
    for cmd in id mkdir; do ln -s "$(command -v "$cmd")" "$toolbin/$cmd"; done
    printf '#!/bin/sh\nprintf "Linux\\n"\n' > "$toolbin/uname"
    printf '#!/bin/sh\nexit 1\n' > "$toolbin/grep"
    chmod +x "$toolbin/uname" "$toolbin/grep"
    cat >"$toolbin/apt-get" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$DEPS_LOG"
case "$*" in
    'install bash git') ;;
    *) exit 82 ;;
esac
for name in bash git; do
    printf '#!/bin/sh\nfor last do :; done\nprintf "#!/bin/sh\\nexit 0\\n" > "$last/shell_tools.sh"\n' > "$TOOLS/$name"
    /bin/chmod +x "$TOOLS/$name"
done
SH
    printf '#!/bin/sh\nexec "$@"\n' > "$toolbin/sudo"
    chmod +x "$toolbin/apt-get" "$toolbin/sudo"
    export TOOLS="$toolbin" DEPS_LOG="$BATS_TEST_TMPDIR/packages.log"
}

@test "installer reports apt prerequisites but does not install anything by default" {
    fake_dependency_path
    run env PATH="$toolbin" /bin/sh "$repo/install.sh" --dir "$target"
    [ "$status" -eq 0 ]
    [[ "$output" == *"包管理器：apt-get"* && "$output" == *"bash git"* ]]
    [ ! -e "$DEPS_LOG" ]
    [ ! -e "$target" ]
    [ "$EUID" -ne 0 ] || skip 'ordinary user required to test apply'
    run env PATH="$toolbin" /bin/sh "$repo/install.sh" --apply --dir "$target"
    [ "$status" -eq 1 ]
    [[ "$output" == *"未同意安装依赖"* ]]
    [ ! -e "$DEPS_LOG" ]
    [ ! -e "$target" ]
}

@test "explicit dependency consent uses the existing package manager, then clones" {
    [ "$EUID" -ne 0 ] || skip 'ordinary user required to test apply'
    fake_dependency_path
    run env PATH="$toolbin" /bin/sh "$repo/install.sh" --apply --install-deps --dir "$target"
    [ "$status" -eq 0 ]
    [ "$(cat "$DEPS_LOG")" = 'install bash git' ]
    [ -f "$target/shell_tools.sh" ]
    run env PATH="$toolbin" /bin/sh "$repo/install.sh" --apply --install-deps --dir "$target"
    [ "$status" -eq 1 ]
    [ "$(cat "$DEPS_LOG")" = 'install bash git' ]
}

@test "OpenWrt detects apk before opkg and lists the Git HTTPS transport" {
    fake_dependency_path
    rm "$toolbin/uname" "$toolbin/grep"
    printf '#!/bin/sh\nprintf "Linux\\n"\n' > "$toolbin/uname"
    printf '#!/bin/sh\nexit 0\n' > "$toolbin/grep"
    printf '#!/bin/sh\nexit 83\n' > "$toolbin/apk"
    cp "$toolbin/apk" "$toolbin/opkg"
    chmod +x "$toolbin/uname" "$toolbin/grep" "$toolbin/apk" "$toolbin/opkg"
    run env PATH="$toolbin" /bin/sh "$repo/install.sh" --dir "$target"
    [ "$status" -eq 0 ]
    [[ "$output" == *"openwrt · 包管理器：apk"* && "$output" == *"git-http"* ]]
    [ ! -e "$target" ]
}
