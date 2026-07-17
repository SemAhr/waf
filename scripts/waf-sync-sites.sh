#!/bin/sh

set -eu

SITES_AVAILABLE_DIR="${SITES_AVAILABLE_DIR:-/etc/nginx/sites-available}"
SITES_ENABLED_DIR="${SITES_ENABLED_DIR:-/etc/nginx/sites-enabled}"
MODE="${1:-all}"
TLS_REGEX='^[[:space:]]*ssl_certificate(_key)?[[:space:]]'

log() {
    printf '%s %s\n' '[sync-sites]' "$*"
}

fatal() {
    printf '%s %s\n' '[sync-sites] ERROR:' "$*" >&2
    exit 1
}

is_https_site() {
    file="$1"

    grep -Eq "$TLS_REGEX" "$file"
}

clean_managed_links() {
    mkdir -p "$SITES_ENABLED_DIR"

    for item in "$SITES_ENABLED_DIR"/*; do
        [ -e "$item" ] || [ -L "$item" ] || continue

        if [ -L "$item" ]; then
            target="$(readlink "$item")"
            case "$target" in
                "$SITES_AVAILABLE_DIR"/*|../sites-available/*)
                    rm -f "$item"
                    ;;
                *)
                    fatal "Unmanaged link in $SITES_ENABLED_DIR: $item -> $target"
                    ;;
            esac
        else
            fatal "$SITES_ENABLED_DIR must contain only managed symlinks; found: $item"
        fi
    done
}

link_file() {
    source_file="$1"
    name="$(basename "$source_file")"
    ln -s "$source_file" "$SITES_ENABLED_DIR/$name"
    log "Enabled $name"
}

main() {
    case "$MODE" in
        all|http-only|https-only)
            ;;
        *)
            fatal "Invalid mode: $MODE. Use: all, http-only, or https-only."
            ;;
    esac

    mkdir -p "$SITES_AVAILABLE_DIR" "$SITES_ENABLED_DIR"

    if [ "$MODE" = "all" ] || [ "$MODE" = "http-only" ]; then
        clean_managed_links
    fi

    for file in "$SITES_AVAILABLE_DIR"/*; do
        [ -e "$file" ] || continue
        [ -f "$file" ] || continue

        https_site=false
        if is_https_site "$file"; then
            https_site=true
        fi

        case "$MODE:$https_site" in
            all:*)
                link_file "$file"
                ;;
            http-only:false)
                link_file "$file"
                ;;
            https-only:true)
                name="$(basename "$file")"
                [ -e "$SITES_ENABLED_DIR/$name" ] || link_file "$file"
                ;;
        esac
    done
}

main "$@"
