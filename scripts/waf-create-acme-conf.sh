#!/bin/sh

set -eu

ACME_DIR="${ACME_DIR:-/etc/nginx/acme}"
ACME_CONF="$ACME_DIR/default.conf"
LETSENCRYPT_WEBROOT="${LETSENCRYPT_WEBROOT:-/var/www/_letsencrypt}"

mkdir -p "$ACME_DIR" "$LETSENCRYPT_WEBROOT/.well-known/acme-challenge"

cat > "$ACME_CONF" <<EOF
server {
    listen 80 default_server;
    listen [::]:80 default_server;

    server_name _;

    location ^~ /.well-known/acme-challenge/ {
        root $LETSENCRYPT_WEBROOT;
        default_type text/plain;
        try_files \$uri =404;
    }

    location / {
        return 404;
    }
}
EOF

printf '%s %s\n' '[acme-conf]' "Creada $ACME_CONF"
