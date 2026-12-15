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
