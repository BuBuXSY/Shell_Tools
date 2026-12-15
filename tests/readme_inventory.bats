#!/usr/bin/env bats

setup() {
    repo="$BATS_TEST_TMPDIR/repo"
    mkdir -p "$repo/lib"
    cp -p "$BATS_TEST_DIRNAME/../shell_tools_lint.sh" "$repo/"
    printf '# test library\n' > "$repo/lib/test.sh"
    printf '[![Tools](https://img.shields.io/badge/工具数量-1-blue.svg)](README.md)\n\n`shell_tools_lint.sh`\n' > "$repo/README.md"
    printf '[![Tools](https://img.shields.io/badge/tools-1-blue.svg)](README.en.md)\n\n`shell_tools_lint.sh`\n' > "$repo/README.en.md"
}

@test "both README inventory badges match the script count" {
    run env -u GITHUB_ACTIONS "$repo/shell_tools_lint.sh" --static-only
    [ "$status" -eq 0 ]
}

@test "local lint reports both badge and inventory errors before failing" {
    printf '[![Tools](https://img.shields.io/badge/tools-2-blue.svg)](README.en.md)\n' > "$repo/README.en.md"
    run env -u GITHUB_ACTIONS "$repo/shell_tools_lint.sh" --static-only
    [ "$status" -eq 1 ]
    [[ "$output" == *"README.en.md 工具数量徽章应为 1"* ]]
    [[ "$output" == *"README.en.md 未登记工具：shell_tools_lint.sh"* ]]
    [[ "$output" == *"发现 2 个问题"* ]]
}
