#!/usr/bin/env bats

setup() {
  command -v python3 >/dev/null || skip 'Python 3 required'
  ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd -P)"
  FIRST="$BATS_TEST_TMPDIR/first.json"
  MIDDLE="$BATS_TEST_TMPDIR/middle.json"
  LAST="$BATS_TEST_TMPDIR/last.json"
  cat > "$FIRST" <<'JSON'
{"schema_version":1,"mode":"collect","captured_at":"2026-01-01T09:00:00Z","thresholds":{"disk_percent":90,"memory_percent":90},"hosts":[{"id":"edge-a","groups":["lab","edge"],"status":"ok","memory_used_percent":40,"system_disk_used_percent":52,"load_1m":0.4,"collection_warnings":0,"ssh_alias":"do-not-export"},{"id":"app-a","groups":["lab"],"status":"ok","memory_used_percent":60,"system_disk_used_percent":30}]}
JSON
  cat > "$MIDDLE" <<'JSON'
{"schema_version":1,"mode":"collect","captured_at":"2026-01-01T11:00:00+01:00","thresholds":{"disk_percent":90,"memory_percent":90},"hosts":[{"id":"edge-a","groups":["edge","lab"],"status":"unavailable","load_1m":0.8,"system_disk_used_percent":58},{"id":"app-a","groups":["lab"],"status":"ok","system_disk_used_percent":35}]}
JSON
  cat > "$LAST" <<'JSON'
{"schema_version":1,"mode":"collect","captured_at":"2026-01-01T11:00:00.250Z","thresholds":{"disk_percent":80,"memory_percent":90},"hosts":[{"id":"edge-a","groups":["edge"],"status":"warning","memory_used_percent":91,"system_disk_used_percent":81,"load_1m":0.3,"reason":"private failure text"},{"id":"db-a","groups":["lab"],"status":"failed","memory_used_percent":21}]}
JSON
}

run_trends() {
  run python3 "$ROOT/lib/fleet_trends.py" "$@"
}

@test "fleet trends sort captures, join hosts and distinguish missing from zero" {
  run_trends --format json "$LAST" "$FIRST" "$MIDDLE"
  [ "$status" -eq 0 ]
  [[ "$output" != *"do-not-export"* && "$output" != *"private failure text"* ]]
  python3 -c '
import json, sys
data = json.loads(sys.argv[1])
assert data["schema_version"] == 1 and data["mode"] == "fleet_trends"
assert data["distinct_capture_times"] == 3 and data["thresholds_vary"] is True
app, db, edge = data["hosts"]
assert [h["id"] for h in (app, db, edge)] == ["app-a", "db-a", "edge-a"]
assert app["observed_in_latest_input"] is False
assert app["metrics"]["memory_used_percent"]["latest"] is None
assert app["metrics"]["memory_used_percent"]["delta"] is None
assert app["metrics"]["system_disk_used_percent"]["delta"] == 5
assert db["series"][0]["memory_used_percent"] is None
assert edge["observed_in_latest_input"] is True
assert edge["metrics"]["load_1m"]["delta"] == -0.1
assert edge["metrics"]["system_disk_used_percent"]["delta"] == 29
assert edge["metrics"]["memory_used_percent"]["samples"] == 2
assert edge["series"][0]["collection_warnings"] == 0
assert [s["thresholds"]["disk_percent"] for s in edge["series"]] == [90,90,80]
assert edge["series"][1]["captured_at"] == "2026-01-01T10:00:00+00:00"
assert edge["series"][-1]["captured_at"] == "2026-01-01T11:00:00.250000+00:00"
' "$output"
}

@test "fleet trends support CSV and filter group membership at each capture" {
  run_trends --format csv --group lab "$LAST" "$FIRST" "$MIDDLE"
  [ "$status" -eq 0 ]
  python3 -c '
import csv, io, sys
rows = list(csv.DictReader(io.StringIO(sys.argv[1])))
assert len(rows) == 5
assert {r["id"] for r in rows} == {"app-a", "db-a", "edge-a"}
assert [r["memory_used_percent"] for r in rows if r["id"] == "edge-a"] == ["40", ""]
assert [r["disk_warn_percent"] for r in rows if r["id"] == "db-a"] == ["80"]
' "$output"
  run_trends --target app-a "$FIRST" "$LAST"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RAM 60%"*"absent from latest input"* && "$output" != *"edge-a |"* ]]
}

@test "fleet trends do not double-count an identical replay and reject conflicts" {
  run_trends --format json "$FIRST" "$FIRST" "$MIDDLE"
  [ "$status" -eq 0 ]
  python3 -c '
import json,sys
assert [h["observations"] for h in json.loads(sys.argv[1])["hosts"]] == [2,2]
' "$output"
  sed 's/"memory_used_percent":40/"memory_used_percent":41/' "$FIRST" > "$BATS_TEST_TMPDIR/conflict.json"
  run_trends "$FIRST" "$BATS_TEST_TMPDIR/conflict.json" "$MIDDLE"
  [ "$status" -eq 2 ]
  [[ "$output" == *"conflicting observations"* ]]
  run_trends "$FIRST" "$FIRST"
  [ "$status" -eq 2 ]
  [[ "$output" == *"two distinct capture times"* ]]
}

@test "fleet trends reject malformed schema, unsafe labels, and invalid measurements" {
  for change in \
    's/"collect"/"plan"/' \
    's/"schema_version":1/"schema_version":true/' \
    's/"mode":"collect"/"mode":"collect","mode":"collect"/' \
    's/"edge-a"/"=1+1"/' \
    's/"app-a"/"EDGE-A"/' \
    's/"memory_used_percent":40/"memory_used_percent":true/' \
    's/"memory_used_percent":40/"memory_used_percent":101/' \
    's/"memory_used_percent":40/"memory_used_percent":NaN/' \
    's/"captured_at":"2026-01-01T09:00:00Z"/"captured_at":"2026-01-01T09:00:00"/'; do
    sed "$change" "$FIRST" > "$BATS_TEST_TMPDIR/bad.json"
    run_trends --format csv "$MIDDLE" "$BATS_TEST_TMPDIR/bad.json"
    [ "$status" -eq 2 ]
    [[ "$output" == *"report #2"* && "$output" != captured_at,id,* ]]
  done
}

@test "fleet trends reject special and oversized inputs and never write reports" {
  cp "$FIRST" "$BATS_TEST_TMPDIR/before"
  ln -s "$FIRST" "$BATS_TEST_TMPDIR/link"
  mkfifo "$BATS_TEST_TMPDIR/pipe"
  python3 -c 'import sys; open(sys.argv[1],"w").write(" " * 65537)' "$BATS_TEST_TMPDIR/oversize"
  for bad in link pipe oversize; do
    run_trends "$FIRST" "$BATS_TEST_TMPDIR/$bad"
    [ "$status" -eq 2 ]
    [[ "$output" == *"regular"* ]]
  done
  run_trends "$FIRST" "$MIDDLE"
  [ "$status" -eq 0 ]
  cmp "$FIRST" "$BATS_TEST_TMPDIR/before"
}
