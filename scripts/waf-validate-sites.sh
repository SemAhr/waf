#!/bin/sh

set -eu

SITES_AVAILABLE_DIR="${SITES_AVAILABLE_DIR:-/etc/nginx/sites-available}"
TLS_REGEX='^[[:space:]]*ssl_certificate(_key)?[[:space:]]'

log() {
    printf '%s %s\n' '[validate-sites]' "$*"
}

error() {
    printf '%s %s\n' '[validate-sites] ERROR:' "$*" >&2
}

validate_file() {
    file="$1"

    tls_count="$(grep -E "$TLS_REGEX" "$file" 2>/dev/null | wc -l | tr -d '[:space:]')"

    marker_before_first_directive="$(awk '
        /^[[:space:]]*$/ { next }
        /^[[:space:]]*#/ {
            if ($0 ~ /^[[:space:]]*#[[:space:]]*https_site[[:space:]]*$/) {
                print "yes"
                exit
            }
            next
        }
        { print "no"; exit }
        END { }
    ' "$file")"

    if [ -z "$marker_before_first_directive" ]; then
        marker_before_first_directive="no"
    fi

    if [ "$tls_count" -gt 0 ] && [ "$marker_before_first_directive" != "yes" ]; then
        error "$(basename "$file") contains active TLS directives, but does not declare this marker before the first active directive:"
        error "# https_site"
        return 1
    fi

    if [ "$tls_count" -eq 0 ] && [ "$marker_before_first_directive" = "yes" ]; then
        error "$(basename "$file") declares '# https_site', but does not contain active TLS directives."
        return 1
    fi

    return 0
}

main() {
    [ -d "$SITES_AVAILABLE_DIR" ] || {
        log "$SITES_AVAILABLE_DIR does not exist; creating it empty."
        mkdir -p "$SITES_AVAILABLE_DIR"
    }

    status=0
    found=0

    for file in "$SITES_AVAILABLE_DIR"/*; do
        [ -e "$file" ] || continue
        [ -f "$file" ] || continue
        found=1

        if ! validate_file "$file"; then
            status=1
        fi
    done

    if [ "$found" -eq 0 ]; then
        log "No files to validate in $SITES_AVAILABLE_DIR."
    fi

    exit "$status"
}

main "$@"
