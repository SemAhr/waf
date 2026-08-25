#!/bin/sh

set -eu

LETSENCRYPT_WEBROOT="${LETSENCRYPT_WEBROOT:-/var/www/_letsencrypt}"
CERT_RENEWAL_CHECK_INTERVAL="${CERT_RENEWAL_CHECK_INTERVAL:-24h}"

export LETSENCRYPT_WEBROOT CERT_RENEWAL_CHECK_INTERVAL

log() {
    printf '%s %s\n' '[entrypoint]' "$*"
}

fatal() {
    printf '%s %s\n' '[entrypoint] ERROR:' "$*" >&2
    exit 1
}

is_true() {
    [ "${1:-}" = "true" ]
}

require_env() {
    variable_name="$1"
    eval "variable_value=\${${variable_name}:-}"

    if [ -z "$variable_value" ]; then
        fatal "The ${variable_name} variable is required."
    fi
}

validate_interval_if_needed() {
    [ "${AUTO_RELOAD_CERTS:-false}" = "true" ] || return 0

    if ! printf '%s' "$CERT_RENEWAL_CHECK_INTERVAL" | grep -Eq '^[1-9][0-9]*[smhd]$'; then
        fatal "CERT_RENEWAL_CHECK_INTERVAL has an invalid format: '$CERT_RENEWAL_CHECK_INTERVAL'. Expected format: positive integer followed by s, m, h, or d; minimum allowed value: 1h."
    fi

    number="${CERT_RENEWAL_CHECK_INTERVAL%[smhd]}"
    unit="${CERT_RENEWAL_CHECK_INTERVAL#$number}"

    case "$unit" in
        s) multiplier=1 ;;
        m) multiplier=60 ;;
        h) multiplier=3600 ;;
        d) multiplier=86400 ;;
        *) fatal "CERT_RENEWAL_CHECK_INTERVAL has an invalid unit: '$CERT_RENEWAL_CHECK_INTERVAL'." ;;
    esac

    seconds=$((number * multiplier))
    if [ "$seconds" -lt 3600 ]; then
        fatal "CERT_RENEWAL_CHECK_INTERVAL must be equal to or greater than 1h: '$CERT_RENEWAL_CHECK_INTERVAL'."
    fi
}

validate_common_env() {
    if [ "${AUTO_RELOAD_CERTS:-false}" = "true" ] && [ "${LETSENCRYPT_ENABLED:-false}" != "true" ]; then
        fatal "AUTO_RELOAD_CERTS requires LETSENCRYPT_ENABLED=true."
    fi

    validate_interval_if_needed
}

prepare_directories() {
    # The static Nginx layout is created at image build time in the Containerfile.
    # Runtime initialization only protects paths that may be empty volumes,
    # bind mounts, or ephemeral container filesystems.
    mkdir -p \
        "$LETSENCRYPT_WEBROOT/.well-known/acme-challenge" \
        /etc/letsencrypt \
        /var/lib/letsencrypt \
        /var/log/letsencrypt \
        /var/cache/nginx \
        /tmp/nginx-logs \
        /run

    chown -R www-data:www-data "$LETSENCRYPT_WEBROOT" /var/cache/nginx /tmp/nginx-logs 2>/dev/null || true

    touch /tmp/nginx-logs/access.log /tmp/nginx-logs/error.log 2>/dev/null || \
        fatal "Cannot write to /tmp/nginx-logs. If it is a bind mount, fix host permissions or use a container-managed volume."

    chmod 0644 /tmp/nginx-logs/access.log /tmp/nginx-logs/error.log 2>/dev/null || true
}

validate_nginx() {
    log "Validating Nginx configuration..."
    nginx -t
}

start_nginx_background() {
    log "Starting Nginx in the background for HTTP-01 bootstrap..."
    "$@" &
    NGINX_PID="$!"
    export NGINX_PID

    sleep 1
    if ! kill -0 "$NGINX_PID" 2>/dev/null; then
        fatal "Nginx exited during the initial startup."
    fi
}

stop_nginx() {
    if [ -n "${NGINX_PID:-}" ] && kill -0 "$NGINX_PID" 2>/dev/null; then
        log "Stopping Nginx..."
        nginx -s quit 2>/dev/null || kill -QUIT "$NGINX_PID" 2>/dev/null || true
        wait "$NGINX_PID" 2>/dev/null || true
    fi
}

wait_for_nginx() {
    trap 'stop_nginx; exit 0' INT TERM
    wait "$NGINX_PID"
}

run_without_letsencrypt() {
    log "Let's Encrypt integration disabled."

    rm -f /etc/nginx/acme/default.conf
    /usr/local/bin/waf-validate-sites.sh
    /usr/local/bin/waf-sync-sites.sh all
    validate_nginx

    log "Executing: $*"
    exec "$@"
}

run_with_letsencrypt() {
    require_env LETSENCRYPT_EMAIL
    require_env LETSENCRYPT_DOMAINS
    require_env LETSENCRYPT_CERT_NAME

    /usr/local/bin/waf-validate-sites.sh
    /usr/local/bin/waf-create-acme-conf.sh
    /usr/local/bin/waf-sync-sites.sh http-only
    validate_nginx

    start_nginx_background "$@"
    trap 'stop_nginx; exit 1' INT TERM EXIT

    /usr/local/bin/letsencrypt-bootstrap.sh

    /usr/local/bin/waf-sync-sites.sh https-only
    validate_nginx
    nginx -s reload

    if [ "${AUTO_RELOAD_CERTS:-false}" = "true" ]; then
        /usr/local/bin/letsencrypt-renew.sh &
        log "Automatic renewal enabled."
    else
        log "Automatic renewal disabled."
    fi

    trap - EXIT
    wait_for_nginx
}

main() {
    prepare_directories
    validate_common_env

    if is_true "${LETSENCRYPT_ENABLED:-false}"; then
        run_with_letsencrypt "$@"
    else
        run_without_letsencrypt "$@"
    fi
}

main "$@"
