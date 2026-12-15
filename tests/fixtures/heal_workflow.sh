# No real power controls, settings, or files are used.
set -euo pipefail
source "$1/lib/adaptive_optimize.sh"
source "$1/lib/heal_workflow.sh"
HEAL_STATE="$2/state"
live_file="$2/live"
printf 'powersave\n' > "$live_file"
opt_is_linux() { return 0; }
opt_root() { return 0; }
# Use simple fake flags outside of positional parameter scope.
fixture=$2
opt_confirm() { [[ ! -e "$fixture/refuse" ]]; }
tuned-adm() {
    case "$1" in
        active) printf 'Current active profile: %s\n' "$(cat "$live_file")" ;;
        recommend) echo balanced ;;
        verify) [[ ! -e "$fixture/fail-balanced" || "$(cat "$live_file")" != balanced ]] ;;
        profile) printf '%s\n' "$2" > "$live_file" ;;
    esac
}
heal_plan_profile
[[ ! -e "$HEAL_STATE" ]]
case "$3" in
    roundtrip)
        heal_transaction apply
        [[ "$(cat "$live_file")" == balanced ]]
        backups=("$HEAL_STATE"/tuned.*)
        id=${backups[0]##*/}
        heal_transaction rollback "$id"
        [[ "$(cat "$live_file")" == powersave ]]
        node -e 'const rows=require("fs").readFileSync(process.argv[1],"utf8").trim().split("\n").map(JSON.parse); if(rows.length!==4||rows[0].phase!=="intent"||rows[1].result!=="verified"||rows[2].action!=="rollback"||rows[3].result!=="verified")process.exit(1)' "$HEAL_STATE/audit.jsonl"
        ;;
    guards)
        touch "$fixture/refuse"
        if heal_transaction apply; then exit 10; fi
        [[ ! -e "$HEAL_STATE" ]]
        rm "$fixture/refuse"
        mkdir -m 700 "$HEAL_STATE"
        ln -s "$fixture/foreign-log" "$HEAL_STATE/audit.jsonl"
        if heal_transaction apply; then exit 10; fi
        [[ "$(cat "$live_file")" == powersave && ! -e "$fixture/foreign-log" ]]
        rm "$HEAL_STATE/audit.jsonl"
        touch "$fixture/fail-balanced"
        if heal_transaction apply; then exit 10; fi
        [[ "$(cat "$live_file")" == powersave ]]
        rm "$fixture/fail-balanced"
        heal_transaction apply
        latest=$(tail -n 1 "$HEAL_STATE/audit.jsonl" | node -e 'process.stdout.write(JSON.parse(require("fs").readFileSync(0, "utf8")).id)')
        for old in "$HEAL_STATE"/tuned.*; do
            id=${old##*/}
            if [[ "$id" != "$latest" ]]; then if heal_transaction rollback "$id"; then exit 11; fi; fi
        done
        printf 'throughput-performance\n' > "$live_file"
        if heal_transaction rollback "$latest"; then exit 12; fi
        [[ "$(cat "$live_file")" == throughput-performance ]]
        ;;
esac
