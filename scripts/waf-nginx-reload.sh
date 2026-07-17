#!/bin/sh

set -eu

printf '%s %s\n' '[nginx-reload]' 'Validating Nginx configuration...'
nginx -t

printf '%s %s\n' '[nginx-reload]' 'Reloading Nginx...'
nginx -s reload
