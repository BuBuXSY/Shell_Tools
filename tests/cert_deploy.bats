#!/usr/bin/env bats

setup() {
    REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd -P)"
}

@test "certificate deployment rejects stale Nginx paths" {
    run bash -c '
        source "$1/install_cert.sh"
        LOG_FILE=/dev/null
        nginx() { printf "ssl_certificate /etc/nginx/cert_file/fullchain.pem;\nssl_certificate_key /etc/nginx/cert_file/key.pem;\n"; }
        verify_nginx_certificate_deployment /etc/nginx/ssl/new.fullchain.pem /etc/nginx/ssl/new.key.pem
    ' _ "$REPO_ROOT"
    [ "$status" -eq 1 ]
    [[ "$output" == *"没有引用刚部署的证书"* ]]
}

@test "certificate deployment requires exact paths" {
    run bash -c '
        source "$1/install_cert.sh"
        LOG_FILE=/dev/null
        nginx() { printf "ssl_certificate /etc/nginx/ssl/new.fullchain.pem.old;\nssl_certificate_key /etc/nginx/ssl/new.key.pem.old;\n"; }
        verify_nginx_certificate_deployment /etc/nginx/ssl/new.fullchain.pem /etc/nginx/ssl/new.key.pem
    ' _ "$REPO_ROOT"
    [ "$status" -eq 1 ]
}

@test "certificate deployment accepts active Nginx paths" {
    run bash -c '
        source "$1/install_cert.sh"
        LOG_FILE=/dev/null
        nginx() { printf "ssl_certificate     /etc/nginx/ssl/new.fullchain.pem;\nssl_certificate_key /etc/nginx/ssl/new.key.pem;\n"; }
        verify_nginx_certificate_deployment /etc/nginx/ssl/new.fullchain.pem /etc/nginx/ssl/new.key.pem
    ' _ "$REPO_ROOT"
    [ "$status" -eq 0 ]
    [[ "$output" == *"已引用新证书"* ]]
}

@test "certificate plan defaults to P-384 and allows an explicit P-256 override" {
    run bash "$REPO_ROOT/install_cert.sh" --plan
    [ "$status" -eq 0 ]
    [[ "$output" == *"ECDSA: ec-384"* ]]

    run bash "$REPO_ROOT/install_cert.sh" --keylength ec-256 --plan
    [ "$status" -eq 0 ]
    [[ "$output" == *"ECDSA: ec-256"* ]]
}

@test "invalid or missing certificate key length fails before deployment" {
    run bash "$REPO_ROOT/install_cert.sh" --keylength ec-521 --plan
    [ "$status" -eq 2 ]
    [[ "$output" == *"只接受 ec-384 或 ec-256"* ]]

    run bash "$REPO_ROOT/install_cert.sh" --keylength
    [ "$status" -eq 2 ]
}

@test "DNS API issuance uses P-384 by default" {
    run bash -c '
        source "$1/install_cert.sh"
        LOG_FILE=/dev/null
        DOMAIN=example.test
        DNS_METHOD=api
        DNS_PROVIDER=dns_fixture
        acme.sh() { [[ "$*" == "--issue --dns dns_fixture --keylength ec-384 -d example.test" ]]; }
        issue_certificate
    ' _ "$REPO_ROOT"
    [ "$status" -eq 0 ]
}

@test "manual DNS issuance passes the selected curve but renewal does not override it" {
    run bash -c '
        source "$1/install_cert.sh"
        LOG_FILE=/dev/null
        DOMAIN=example.test
        DNS_METHOD=manual
        CERT_KEY_LENGTH=ec-256
        count=0
        acme.sh() {
            count=$((count + 1))
            case "$1" in
                --issue)
                    [[ "$*" == "--issue --dns -d example.test --keylength ec-256 --yes-I-know-dns-manual-mode-enough-go-ahead-please" ]] || exit 91
                    return 1
                    ;;
                --renew)
                    [[ "$*" == "--renew --ecc -d example.test --yes-I-know-dns-manual-mode-enough-go-ahead-please" ]] || exit 92
                    ;;
                *) exit 93 ;;
            esac
        }
        issue_certificate <<< $'"'"'\n'"'"'
        [[ "$count" -eq 2 ]]
    ' _ "$REPO_ROOT"
    [ "$status" -eq 0 ]
}

@test "routine renewal ignores the new issuance curve" {
    run bash -c '
        source "$1/install_cert.sh"
        LOG_FILE=/dev/null
        DOMAIN=example.test
        acme.sh() { [[ "$*" == "--renew --ecc -d example.test" ]]; }
        renew_certificate
    ' _ "$REPO_ROOT"
    [ "$status" -eq 0 ]
}
