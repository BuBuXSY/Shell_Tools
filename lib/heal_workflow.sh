#!/usr/bin/env bash
# A deliberately narrow, local workflow. Shared TuneD probes are loaded by the caller.
HEAL_VERSION='1.0.0'
HEAL_STATE=/root/.shellbento-self-heal

heal_profile() { [[ "$1" =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}$ ]]; }
heal_verify() {
    [[ "$(opt_tuned_current)" == "$1" ]] && LC_ALL=C tuned-adm verify >/dev/null 2>&1
}
heal_backend() { opt_is_linux && opt_has tuned-adm; }
heal_candidate() {
    heal_backend && [[ "$(opt_tuned_recommend)" == balanced ]] &&
        heal_profile "$1" && heal_verify "$1"
}
heal_ready_apply() {
    if ! heal_backend || ! opt_root; then
        opt_err '需要原生 Linux、已运行的 TuneD 和管理员权限。'
        return 1
    fi
}
heal_private_dir() {
    [[ -d "$1" && ! -L "$1" && -O "$1" && "$(stat -c '%a' -- "$1" 2>/dev/null)" == 700 ]]
}
heal_private_file() {
    [[ -f "$1" && ! -L "$1" && -O "$1" && "$(stat -c '%a:%h' -- "$1" 2>/dev/null)" == 600:1 ]]
}
heal_lock() {
    if [[ ! -e "$HEAL_STATE" && ! -L "$HEAL_STATE" ]]; then mkdir -m 700 -- "$HEAL_STATE" 2>/dev/null || return 1; fi
    heal_private_dir "$HEAL_STATE" && mkdir -m 700 -- "$HEAL_STATE/lock" 2>/dev/null
}
heal_event() {
    local backup=$1 action=$2 phase=$3 result=$4 from=$5 to=$6
    local log="$HEAL_STATE/audit.jsonl" machine now
    if [[ ! -e "$log" && ! -L "$log" ]]; then
        (umask 077; set -o noclobber; : > "$log") || return 1
    fi
    heal_private_file "$log" || return 1
    now=$(date -u '+%Y-%m-%dT%H:%M:%SZ') || return 1
    machine=$(uname -n | LC_ALL=C tr -cd 'A-Za-z0-9._-' | cut -c 1-128) || return 1
    printf '{"schema_version":1,"time":"%s","host":"%s","workflow_version":"%s","id":"%s","action":"%s","phase":"%s","result":"%s","before":"%s","target":"%s"}\n' \
        "$now" "${machine:-local}" "$HEAL_VERSION" "$backup" "$action" "$phase" "$result" "$from" "$to" >> "$log"
}
heal_plan_profile() {
    local current
    current=$(opt_tuned_current 2>/dev/null) || current=''
    if ! heal_candidate "$current"; then
        opt_err '没有已验证的原生 Linux TuneD 基线，或本机未推荐 balanced；不可应用。'
        return 3
    fi
    printf 'TuneD: %s -> balanced\n' "$current"
    if [[ "$current" == balanced ]]; then printf '%s\n' '✅ 已符合目标，不需要变更。'; return 0; fi
    printf '%s\n' '👀 预览：确认后备份当前配置名，切换并校验；失败会在安全条件下尝试恢复。'
}
heal_read_backup() {
    local id=$1 dir latest
    [[ "$id" =~ ^tuned\.[A-Za-z0-9]{6}$ ]] || return 1
    dir="$HEAL_STATE/$id"
    heal_private_dir "$HEAL_STATE" && heal_private_dir "$dir" &&
        heal_private_file "$dir/before" && heal_private_file "$dir/after" || return 1
    heal_private_file "$HEAL_STATE/audit.jsonl" || return 1
    latest=$(tail -n 1 -- "$HEAL_STATE/audit.jsonl") || return 1
    [[ "$latest" == *"\"id\":\"$id\","* ]] || return 1
    IFS= read -r HEAL_BEFORE < "$dir/before" && IFS= read -r HEAL_AFTER < "$dir/after" || return 1
    heal_profile "$HEAL_BEFORE" && [[ "$HEAL_AFTER" == balanced && "$HEAL_BEFORE" != "$HEAL_AFTER" ]]
}
heal_restore_known() {
    local expected=$1 original=$2 live
    live=$(opt_tuned_current) || return 1
    # Never overwrite a third state that appeared between the write and verification.
    [[ "$live" == "$expected" || "$live" == "$original" ]] || return 1
    heal_verify "$original" || opt_tuned_set "$original"
}
heal_transaction() (
    local op=$1 id=${2:-} from to dir result code
    heal_ready_apply || return 3
    if [[ "$op" == apply ]]; then
        from=$(opt_tuned_current) || return 3
        heal_candidate "$from" || { opt_err 'TuneD 基线未验证，或系统未推荐 balanced。'; return 3; }
        to=balanced
        if [[ "$from" == "$to" ]]; then printf '%s\n' '✅ 已符合目标，未写入。'; return 0; fi
    else
        heal_read_backup "$id" || { opt_err '无法验证此备份。'; return 3; }
        from=$HEAL_AFTER; to=$HEAL_BEFORE
    fi
    [[ "$(opt_tuned_current)" == "$from" ]] || { opt_err '当前配置和计划不符，拒绝覆盖。'; return 3; }
    printf 'TuneD: %s -> %s\n' "$from" "$to"
    opt_confirm || return 3
    heal_lock || { opt_err '无法获得本机事务锁或状态目录不安全。'; return 3; }
    trap 'rmdir -- "$HEAL_STATE/lock" 2>/dev/null || true' EXIT
    if [[ "$op" == apply ]]; then
        heal_candidate "$from" || return 3
        dir=$(opt_new_backup "$HEAL_STATE" tuned) || return 4
        id=${dir##*/}
        (umask 077; printf '%s\n' "$from" > "$dir/before" && printf '%s\n' "$to" > "$dir/after") || return 4
    else
        heal_read_backup "$id" && [[ "$from" == "$HEAL_AFTER" && "$to" == "$HEAL_BEFORE" ]] || return 3
    fi
    [[ "$(opt_tuned_current)" == "$from" ]] || { opt_err '发现并发变更，未写入。'; return 3; }
    heal_event "$id" "$op" intent pending "$from" "$to" ||
        { opt_err '无法写入审计日志，未修改设置。'; return 4; }
    printf 'Audit transaction: %s\n' "$id"
    if opt_tuned_set "$to"; then result=verified; code=0
    elif heal_restore_known "$to" "$from"; then result=reverted; code=4
    else result=manual_check; code=4
    fi
    heal_event "$id" "$op" outcome "$result" "$from" "$to" ||
        { opt_err "已执行事务，但结果无法写入审计。请人工核对：$id ($result)"; return 4; }
    printf 'Result: %s | Backup ID: %s\n' "$result" "$id"
    return "$code"
)
