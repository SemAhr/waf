#!/bin/sh

set -eu

CERT_RENEWAL_CHECK_INTERVAL="${CERT_RENEWAL_CHECK_INTERVAL:-24h}"
LETSENCRYPT_CONFIG_DIR="${LETSENCRYPT_CONFIG_DIR:-/etc/letsencrypt}"
LETSENCRYPT_WORK_DIR="${LETSENCRYPT_WORK_DIR:-/var/lib/letsencrypt}"
LETSENCRYPT_LOGS_DIR="${LETSENCRYPT_LOGS_DIR:-/var/log/letsencrypt}"

log() {
    printf '%s %s\n' '[letsencrypt-renew]' "$*"
}

fatal() {
    printf '%s %s\n' '[letsencrypt-renew] ERROR:' "$*" >&2
    exit 1
}

interval_to_seconds() {
    value="$1"

    case "$value" in
        *[!0123456789smhd]*|'')
            return 1
            ;;
    esac

    if ! printf '%s' "$value" | grep -Eq '^[1-9][0-9]*[smhd]$'; then
        return 1
    fi

    number="${value%[smhd]}"
    unit="${value#$number}"

    case "$unit" in
        s) multiplier=1 ;;
        m) multiplier=60 ;;
        h) multiplier=3600 ;;
        d) multiplier=86400 ;;
        *) return 1 ;;
    esac

    seconds=$((number * multiplier))
    [ "$seconds" -ge 3600 ] || return 2

    printf '%s\n' "$seconds"
}

main() {
    seconds="$(interval_to_seconds "$CERT_RENEWAL_CHECK_INTERVAL")" || rc="$?"

    if [ "${rc:-0}" = "1" ]; then
        fatal "CERT_RENEWAL_CHECK_INTERVAL has an invalid format: '$CERT_RENEWAL_CHECK_INTERVAL'. Expected format: positive integer followed by s, m, h, or d; minimum allowed value: 1h."
    fi

    if [ "${rc:-0}" = "2" ]; then
        fatal "CERT_RENEWAL_CHECK_INTERVAL must be equal to or greater than 1h: '$CERT_RENEWAL_CHECK_INTERVAL'."
    fi

    log "Renewal loop started every $CERT_RENEWAL_CHECK_INTERVAL ($seconds seconds)."

    while :; do
        sleep "$seconds"
        log "Running certbot renew."
        certbot renew \
            --config-dir "$LETSENCRYPT_CONFIG_DIR" \
            --work-dir "$LETSENCRYPT_WORK_DIR" \
            --logs-dir "$LETSENCRYPT_LOGS_DIR" \
            --deploy-hook /usr/local/bin/waf-nginx-reload.sh
    done
}

main "$@"
