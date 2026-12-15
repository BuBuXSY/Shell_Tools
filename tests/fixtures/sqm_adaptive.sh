# Local UCI/TC fixture only. Never reads or writes the host router configuration.
load_sqm_fixture() {
    local dir=$1
    OPT_FIXTURE_DIR=$dir
    OPT_CONFIG="$dir/sqm"
    OPT_STATE="$dir/backups"
    OPT_SQM_INIT="$dir/sqm-init"
    printf 'download=10000\nupload=3000\n' > "$OPT_CONFIG"
    printf '#!/bin/sh\nexit 0\n' > "$OPT_SQM_INIT"
    chmod +x "$OPT_SQM_INIT"
}

opt_is_openwrt() { return 0; }
opt_root() { return 0; }
opt_confirm() { return 0; }
opt_has() { command -v "$1" >/dev/null 2>&1; }
opt_sqm_restart() {
    if [[ -e "$OPT_FIXTURE_DIR/fail-next" ]]; then rm -f -- "$OPT_FIXTURE_DIR/fail-next"; return 1; fi
    return 0
}

tc() {
    if [[ -e "$OPT_FIXTURE_DIR/no-live-qdisc" ]]; then
        printf 'qdisc noqueue 0: root refcnt 2\n'
    else
        printf 'qdisc cake 8001: root refcnt 2\n'
    fi
}

uci() {
    local f=$OPT_CONFIG kv key val tmp
    while (( $# )); do
        case "$1" in
            -q) shift ;;
            -c) f="$2/sqm"; shift 2 ;;
            -P) shift 2 ;;
            *) break ;;
        esac
    done
    case "$1:$2" in
        get:sqm.wan) echo queue ;;
        get:sqm.wan.enabled) echo 1 ;;
        get:sqm.wan.interface) echo wan0 ;;
        get:sqm.wan.qdisc) echo cake ;;
        get:sqm.wan.download) sed -n 's/^download=//p' "$f" ;;
        get:sqm.wan.upload) sed -n 's/^upload=//p' "$f" ;;
        get:firewall.*.flow_offloading_hw)
            if [[ -e "$OPT_FIXTURE_DIR/hw-offload" ]]; then echo 1; else echo 0; fi ;;
        get:firewall.*.flow_offloading) echo 0 ;;
        show:sqm) printf "sqm.wan=queue\nsqm.wan.enabled='1'\n" ;;
        changes:sqm)
            if [[ -e "$OPT_FIXTURE_DIR/pending" ]]; then echo "sqm.wan.download='1234'"; fi ;;
        commit:sqm) return 0 ;;
        set:sqm.wan.*)
            kv=${2#sqm.wan.}; key=${kv%%=*}; val=${kv#*=}
            [[ "$key" == download || "$key" == upload ]] || return 1
            tmp=$(mktemp "${f}.fixture.XXXXXX") || return 1
            awk -F= -v k="$key" -v v="$val" '$1==k {$0=k"="v} {print}' "$f" > "$tmp" &&
                mv -- "$tmp" "$f" ;;
        *) return 1 ;;
    esac
}
