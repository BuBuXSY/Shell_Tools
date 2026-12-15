#!/usr/bin/env bats

setup() {
    command -v python3 >/dev/null || skip 'Python 3 required'
    ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd -P)"
    STORE="$(cd "$BATS_TEST_TMPDIR" && pwd -P)/backups"
    mkdir -p "$STORE/tuned.Abc123" "$STORE/finder.Zyx987" "$STORE/sqm.Abc456"
    printf 'throughput-performance\n' > "$STORE/tuned.Abc123/before"
    printf 'balanced\n' > "$STORE/tuned.Abc123/after"
    printf 'unset\n' > "$STORE/finder.Zyx987/before"
    printf '1\n' > "$STORE/finder.Zyx987/after"
    printf 'password=before-secret\n' > "$STORE/sqm.Abc456/before"
    printf 'password=after-secret\n' > "$STORE/sqm.Abc456/after"
    printf 'lan\n' > "$STORE/sqm.Abc456/queue"
    POWER='power-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.json'
    # Windows PowerShell may emit a UTF-8 BOM.
    printf '\357\273\277%s\r\n' '{"kind":"power","before":"a1841308-3541-4fab-bc81-f71556f20b4a","after":"381b4222-f694-41f0-9685-ff5bb260df2e"}' > "$STORE/$POWER"
}

center() { python3 "$ROOT/lib/rollback_center.py" --root "$STORE" "$@"; }

@test "rollback inventory flags age and leaves archives unopened and unchanged" {
    archive="$STORE/router_config_20260101_000000_123.tar.gz"
    printf 'not even a tar archive\n' > "$archive"
    touch -t 202001010000 "$archive"
    mkdir "$STORE/sysctl-optimizer-backup-20260101_000000-123"
    printf 'binary\n' > "$STORE/nginx_20260101_000000.bin"
    run center --format json --older-than-days 30 list
    [ "$status" -eq 0 ]
    python3 -c '
import json,sys
r=json.loads(sys.argv[1]); d={x["kind"]:x for x in r["backups"]}
assert r["schema_version"]==1 and r["read_only"]
assert len(d)==7
assert d["system_config"]["older_than_threshold"] and d["system_config"]["support"]=="inventory_only"
assert not d["sqm"]["older_than_threshold"]
' "$output"
    [ "$(cat "$archive")" = 'not even a tar archive' ]
    run center --format json preview "${archive##*/}"
    [ "$status" -eq 3 ]
    [[ "$output" == *'Inventory only'* && "$output" != *'not even a tar archive'* ]]
}

@test "rollback diff and preview inspect TuneD Finder and Windows power copies without applying" {
    run center diff tuned.Abc123
    [ "$status" -eq 0 ]
    [[ "$output" == *'throughput-performance -> balanced'* ]]
    run center preview tuned.Abc123
    [ "$status" -eq 0 ]
    [[ "$output" == *'balanced -> throughput-performance'* && "$output" == *'Offline preview only'* ]]
    [ "$(cat "$STORE/tuned.Abc123/after")" = balanced ]
    run center --format json preview finder.Zyx987
    [ "$status" -eq 0 ]
    python3 -c '
import json,sys
r=json.loads(sys.argv[1])
assert r["difference"]["before"]=="unset"
assert r["preview"]["performed"] is False and r["preview"]["current_state_checked"] is False
' "$output"
    run center diff "$POWER"
    [ "$status" -eq 0 ]
    [[ "$output" == *'a1841308-3541-4fab-bc81-f71556f20b4a -> 381b4222-f694-41f0-9685-ff5bb260df2e'* ]]
}

@test "rollback SQM differences never print configuration payload contents" {
    run center diff sqm.Abc456 --format json
    [ "$status" -eq 0 ]
    [[ "$output" == *'"changed": true'* && "$output" == *'"contents_redacted": true'* && "$output" != *'secret'* ]]
    run center preview sqm.Abc456
    [ "$status" -eq 0 ]
    [[ "$output" == *'configuration contents withheld'* && "$output" != *'secret'* ]]
}

@test "rollback refuses symlinked ancestors entries and payloads and nonregular files" {
    ln -s "$STORE" "$STORE/../redirect"
    run python3 "$ROOT/lib/rollback_center.py" --root "$STORE/../redirect" list
    [ "$status" -eq 2 ]
    run python3 "$ROOT/lib/rollback_center.py" --root "${STORE%/*}/redirect/tuned.Abc123" list
    [ "$status" -eq 2 ]
    ln -s "$STORE/tuned.Abc123" "$STORE/tuned.Zzz999"
    run center list
    [ "$status" -eq 0 ]
    [[ "$output" == *'Skipped unsafe or inaccessible backup: tuned.Zzz999'* ]]
    run center preview tuned.Zzz999
    [ "$status" -eq 2 ]
    mv "$STORE/tuned.Abc123/before" "$STORE/value"
    ln -s "$STORE/value" "$STORE/tuned.Abc123/before"
    run center diff tuned.Abc123
    [ "$status" -eq 2 ]
    rm "$STORE/tuned.Abc123/before"
    mkfifo "$STORE/tuned.Abc123/before"
    run center diff tuned.Abc123
    [ "$status" -eq 2 ]
}

@test "rollback refuses duplicate IDs path traversal unsafe payloads and write options" {
    second="${STORE%/*}/more"
    mkdir -p "$second/tuned.Abc123"
    run center --root "$second" preview tuned.Abc123
    [ "$status" -eq 2 ]
    [[ "$output" == *'ambiguous'* ]]
    run center preview ../tuned.Abc123
    [ "$status" -eq 2 ]
    run center preview tuned.Abc123 --apply
    [ "$status" -eq 2 ]
    printf 'balanced\nsecret extra line\n' > "$STORE/tuned.Abc123/after"
    run center diff tuned.Abc123
    [ "$status" -eq 2 ]
    [[ "$output" != *'secret extra line'* ]]
    printf '%s\n' '{"kind":"power","kind":"power","before":"bad","after":null}' > "$STORE/$POWER"
    run center diff "$POWER"
    [ "$status" -eq 2 ]
    [[ "$output" == *'duplicate Windows power backup field'* ]]
}
