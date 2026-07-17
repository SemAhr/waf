#!/bin/sh

set -eu

LETSENCRYPT_WEBROOT="${LETSENCRYPT_WEBROOT:-/var/www/_letsencrypt}"
LETSENCRYPT_CONFIG_DIR="${LETSENCRYPT_CONFIG_DIR:-/etc/letsencrypt}"
LETSENCRYPT_WORK_DIR="${LETSENCRYPT_WORK_DIR:-/var/lib/letsencrypt}"
LETSENCRYPT_LOGS_DIR="${LETSENCRYPT_LOGS_DIR:-/var/log/letsencrypt}"

log() {
    printf '%s %s\n' '[letsencrypt-bootstrap]' "$*"
}

fatal() {
    printf '%s %s\n' '[letsencrypt-bootstrap] ERROR:' "$*" >&2
    exit 1
}

trim_domain() {
    printf '%s' "$1" | tr -d '[:space:]'
}

certificate_exists() {
    [ -s "$LETSENCRYPT_CONFIG_DIR/live/$LETSENCRYPT_CERT_NAME/fullchain.pem" ] && \
    [ -s "$LETSENCRYPT_CONFIG_DIR/live/$LETSENCRYPT_CERT_NAME/privkey.pem" ]
}

main() {
    : "${LETSENCRYPT_EMAIL:?LETSENCRYPT_EMAIL is required}"
    : "${LETSENCRYPT_DOMAINS:?LETSENCRYPT_DOMAINS is required}"
    : "${LETSENCRYPT_CERT_NAME:?LETSENCRYPT_CERT_NAME is required}"

    mkdir -p \
        "$LETSENCRYPT_WEBROOT/.well-known/acme-challenge" \
        "$LETSENCRYPT_CONFIG_DIR" \
        "$LETSENCRYPT_WORK_DIR" \
        "$LETSENCRYPT_LOGS_DIR"

    staging_args=""
    if [ "${LETSENCRYPT_STAGING:-false}" = "true" ]; then
        staging_args="--staging"
        log "Using Let's Encrypt staging."
    fi

    set -- certbot certonly \
        --webroot \
        --webroot-path "$LETSENCRYPT_WEBROOT" \
        --config-dir "$LETSENCRYPT_CONFIG_DIR" \
        --work-dir "$LETSENCRYPT_WORK_DIR" \
        --logs-dir "$LETSENCRYPT_LOGS_DIR" \
        --cert-name "$LETSENCRYPT_CERT_NAME" \
        --email "$LETSENCRYPT_EMAIL" \
        --agree-tos \
        --no-eff-email \
        --non-interactive \
        --expand

    if [ -n "$staging_args" ]; then
        set -- "$@" "$staging_args"
    fi

    old_ifs="$IFS"
    IFS=','
    domains_found=0

    for raw_domain in $LETSENCRYPT_DOMAINS; do
        domain="$(trim_domain "$raw_domain")"
        [ -n "$domain" ] || continue
        domains_found=1
        set -- "$@" -d "$domain"
    done

    IFS="$old_ifs"

    [ "$domains_found" -eq 1 ] || fatal "LETSENCRYPT_DOMAINS does not contain any valid domains."

    log "Synchronizing certificate $LETSENCRYPT_CERT_NAME with the declared domains."
    "$@"

    certificate_exists || fatal "Certbot finished without creating the expected files for $LETSENCRYPT_CERT_NAME."

    log "Certificate available at $LETSENCRYPT_CONFIG_DIR/live/$LETSENCRYPT_CERT_NAME/."
}

main "$@"
