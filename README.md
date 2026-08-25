# Nginx WAF container with optional Let's Encrypt integration

This image builds Nginx with ModSecurity, the OWASP Core Rule Set, and the `headers-more` module. At runtime, it can either use externally provided certificates or manage a Let's Encrypt certificate with Certbot using the ACME HTTP-01 `webroot` challenge.

ModSecurity is configured in `DetectionOnly` mode by default. Review the logs and tune the OWASP CRS rules for each protected application before enabling blocking mode.

## Quick start

Build the image from the repository root:

```bash
podman build -t nginx-waf:latest -f Containerfile .
```

Then configure and start the included example:

```bash
cd example
cp .env.example .env
# Edit .env, conf.d/upstreams.conf, and sites-available/*.conf.
podman compose up -d
```

The example uses placeholder domains and backend addresses and is not ready to run unchanged. See [`example/README.md`](example/README.md) for prerequisites, configuration, persistence, and operational guidance.

## Publishing images to Docker Hub

The commands below build and publish multi-architecture images for `linux/amd64` and `linux/arm64`. Run them from the repository root.

### 1. Log in

Authenticate Podman against Docker Hub before pushing manifests:

```bash
podman login docker.io
```

Podman stores the credentials in its authentication file. Do not put Docker Hub passwords or access tokens directly in this README or in shell scripts. A Docker Hub access token is recommended instead of an account password.

### 2. Stable channel

The stable channel uses the selected stable Nginx version. `--manifest` creates a local manifest list instead of a single-architecture image:

```bash
podman build \
  --pull=always \
  --platform linux/amd64,linux/arm64 \
  --build-arg NGINX_WAF_VERSION=0.1.0 \
  --build-arg NGINX_CHANNEL=stable \
  --build-arg NGINX_VERSION=1.30.4 \
  --manifest nginx-waf:0.1.0-nginx1.30.4-alpine3.24.1 \
  .
```

The tag records the WAF version, Nginx version, and Alpine version used by `Containerfile`. Push the immutable version tag first, then publish the channel aliases:

```bash
podman manifest push --all \
  nginx-waf:0.1.0-nginx1.30.4-alpine3.24.1 \
  docker://docker.io/semahr/nginx-waf:0.1.0-nginx1.30.4-alpine3.24.1

podman manifest push --all \
  nginx-waf:0.1.0-nginx1.30.4-alpine3.24.1 \
  docker://docker.io/semahr/nginx-waf:0.1.0-stable

podman manifest push --all \
  nginx-waf:0.1.0-nginx1.30.4-alpine3.24.1 \
  docker://docker.io/semahr/nginx-waf:stable

podman manifest push --all \
  nginx-waf:0.1.0-nginx1.30.4-alpine3.24.1 \
  docker://docker.io/semahr/nginx-waf:latest
```

`latest` points to the stable release in this workflow. The `0.1.0-stable` and `stable` tags are aliases that can move when a new stable image is released; the versioned tag should be used when an immutable reference is required.

### 3. Mainline channel

The mainline channel follows the selected mainline Nginx version. It is published with the same two target architectures:

```bash
podman build \
  --pull=always \
  --platform linux/amd64,linux/arm64 \
  --build-arg NGINX_WAF_VERSION=0.1.0 \
  --build-arg NGINX_CHANNEL=mainline \
  --build-arg NGINX_VERSION=1.31.4 \
  --manifest nginx-waf:0.1.0-nginx1.31.4-alpine3.24.1 \
  .
```

Push the immutable version tag and the mainline aliases:

```bash
podman manifest push --all \
  nginx-waf:0.1.0-nginx1.31.4-alpine3.24.1 \
  docker://docker.io/semahr/nginx-waf:0.1.0-nginx1.31.4-alpine3.24.1

podman manifest push --all \
  nginx-waf:0.1.0-nginx1.31.4-alpine3.24.1 \
  docker://docker.io/semahr/nginx-waf:0.1.0-mainline

podman manifest push --all \
  nginx-waf:0.1.0-nginx1.31.4-alpine3.24.1 \
  docker://docker.io/semahr/nginx-waf:mainline
```

`podman manifest push --all` uploads every architecture image referenced by the local manifest. Clients then pull the image matching their platform automatically. The build may require a configured Podman machine and emulation support when the host cannot build both architectures natively.

### Debian variant

The Debian equivalent is available as [`Containerfile.debian`](Containerfile.debian). Build it explicitly with `-f` and replace the Alpine version in the local tag with the Debian base version:

```bash
podman build \
  --pull=always \
  --platform linux/amd64,linux/arm64 \
  --build-arg NGINX_WAF_VERSION=0.1.0 \
  --build-arg NGINX_CHANNEL=stable-debian \
  --build-arg NGINX_VERSION=1.30.4 \
  --build-arg DEBIAN_VERSION=bookworm-slim \
  --manifest nginx-waf:0.1.0-nginx1.30.4-debian-bookworm \
  -f Containerfile.debian \
  .
```

Use a separate Docker Hub tag namespace for Debian, for example `0.1.0-stable-debian` and `stable-debian`, so Alpine and Debian images are not accidentally mixed under the same channel tag.

### Build arguments

| Argument            | Purpose                                                                                   |
| ------------------- | ----------------------------------------------------------------------------------------- |
| `NGINX_WAF_VERSION` | Version of this WAF image, used in labels and release tags.                               |
| `NGINX_CHANNEL`     | Release channel, such as `stable`, `mainline`, or `stable-debian`.                        |
| `NGINX_VERSION`     | Nginx source version compiled into the image.                                             |
| `DEBIAN_VERSION`    | Debian base image used by `Containerfile.debian`; not used by the Alpine `Containerfile`. |

## Repository layout

Files required to build the image stay at the repository root:

```text
Containerfile
Containerfile.debian
entrypoint.sh
nginx.conf
scripts/
```

Runtime sample files live under `example/`:

```text
example/
├── compose.yaml
├── .env.example
├── conf.d/
├── snippets/
├── sites-available/
├── logs/
└── letsencrypt/
```

To run the sample, copy `example/.env.example` to `example/.env` and edit it for your environment.

## Environment variables

### `LETSENCRYPT_ENABLED`

Enables or disables Certbot management.

```yaml
LETSENCRYPT_ENABLED: "true"
```

| Value           | Behavior                                                                    |
| --------------- | --------------------------------------------------------------------------- |
| `true`          | Enables initial certificate synchronization and optional automatic renewal. |
| Any other value | Disables Let's Encrypt integration completely.                              |

Only the exact value `true` is treated as enabled.

When enabled, these variables are required:

- `LETSENCRYPT_EMAIL`
- `LETSENCRYPT_DOMAINS`
- `LETSENCRYPT_CERT_NAME`

### `AUTO_RELOAD_CERTS`

Controls whether the container keeps a periodic renewal process running.

```yaml
AUTO_RELOAD_CERTS: "true"
```

| Value           | Behavior                                                                                             |
| --------------- | ---------------------------------------------------------------------------------------------------- |
| `true`          | Periodically runs `certbot renew` and reloads Nginx only when Certbot actually renews a certificate. |
| Any other value | Does not run a background renewal loop. Manual renewal is done by recreating the container.          |

Invalid combination:

```yaml
LETSENCRYPT_ENABLED: "false"
AUTO_RELOAD_CERTS: "true"
```

Expected result:

```text
[entrypoint] ERROR: AUTO_RELOAD_CERTS requires LETSENCRYPT_ENABLED=true.
```

### `CERT_RENEWAL_CHECK_INTERVAL`

Interval between automatic renewal checks when `AUTO_RELOAD_CERTS=true`.

Default:

```text
24h
```

Accepted format:

```text
<positive-integer><unit>
```

Supported units:

| Unit | Meaning |
| ---- | ------- |
| `s`  | Seconds |
| `m`  | Minutes |
| `h`  | Hours   |
| `d`  | Days    |

Validation regex:

```regex
^[1-9][0-9]*[smhd]$
```

After syntax validation, the value must be equal to or greater than `3600` seconds (`1h`).

Examples:

```text
60m
12h
24h
1d
```

Invalid examples:

```text
0h
1.5h
24
01:00:00
-1h
```

### `LETSENCRYPT_EMAIL`

Email address used for the ACME account.

```yaml
LETSENCRYPT_EMAIL: "admin@example.com"
```

Required when `LETSENCRYPT_ENABLED=true`.

### `LETSENCRYPT_DOMAINS`

Comma-separated list of all domains that must be present in the certificate.

```yaml
LETSENCRYPT_DOMAINS: "example.com,www.example.com,api.example.com"
```

Rules:

- required when `LETSENCRYPT_ENABLED=true`;
- must contain at least one non-empty value after whitespace is removed;
- domain ownership and DNS validity are verified by the certificate authority, not by this container;
- represents the full desired SAN set;
- is not interpreted as an incremental list.

When this value changes, recreate the container so the bootstrap flow can re-run Certbot with the full desired domain list.

### `LETSENCRYPT_STAGING`

Uses the Let's Encrypt staging environment when set to the exact value `true`.

```yaml
LETSENCRYPT_STAGING: "true"
```

Use staging while testing domains or configuration to avoid production certificate rate limits. Staging certificates are not trusted by browsers. Set this variable to any other value, or omit it, to use the production environment.

### `LETSENCRYPT_CERT_NAME`

Stable Certbot lineage name.

```yaml
LETSENCRYPT_CERT_NAME: "example.com"
```

Required when `LETSENCRYPT_ENABLED=true`.

The container does not derive this from the first domain because changing the order of `LETSENCRYPT_DOMAINS` could otherwise create a different lineage.

Final certificate paths:

```text
/etc/letsencrypt/live/<LETSENCRYPT_CERT_NAME>/fullchain.pem
/etc/letsencrypt/live/<LETSENCRYPT_CERT_NAME>/privkey.pem
```

## HTTPS site classification

Any file under `/etc/nginx/sites-available` that contains active TLS directives must include this marker before the first non-comment, non-blank directive:

```nginx
# https_site
```

Example:

```nginx
# https_site

server {
    listen 443 ssl;

    ssl_certificate /etc/letsencrypt/live/example.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/example.com/privkey.pem;
}
```

The marker means:

> This file contains HTTPS configuration and must be temporarily excluded during Let's Encrypt bootstrap.

It does not mean the certificate must come from Let's Encrypt. When Let's Encrypt is disabled, HTTPS files may use self-signed, internal, corporate, or externally issued certificates.

## TLS directive validation

Active TLS directives are detected with:

```regex
^[[:space:]]*ssl_certificate(_key)?[[:space:]]
```

Validation matrix:

| Active TLS directive | `# https_site` marker before the first active directive | Result                                            |
| -------------------- | ------------------------------------------------------- | ------------------------------------------------- |
| Yes                  | Yes                                                     | Valid HTTPS file.                                 |
| Yes                  | No                                                      | Error. The container exits before starting Nginx. |
| No                   | No                                                      | Valid HTTP or general configuration file.         |
| No                   | Yes                                                     | Error. The marker is inconsistent or stale.       |

Comments and blank lines may precede the marker. A marker placed after an Nginx directive is not recognized. Validation runs before Nginx starts.

## Runtime flow without Let's Encrypt

Condition:

```text
LETSENCRYPT_ENABLED != true
```

Flow:

1. Validate that `AUTO_RELOAD_CERTS` is not `true`.
2. Validate all files in `/etc/nginx/sites-available`.
3. Remove container-managed links from `/etc/nginx/sites-enabled`.
4. Link all valid files from `sites-available` to `sites-enabled`.
5. Remove generated ACME configuration if present.
6. Do not run Certbot.
7. Run `nginx -t`.
8. Start Nginx in the foreground.

In this mode, both HTTP and HTTPS site files are loaded. Any certificates referenced by HTTPS files must already exist before startup.

## Runtime flow with Let's Encrypt

Condition:

```text
LETSENCRYPT_ENABLED=true
```

Flow:

1. Validate required environment variables.
2. Validate `AUTO_RELOAD_CERTS` and `CERT_RENEWAL_CHECK_INTERVAL` when applicable.
3. Validate all files in `/etc/nginx/sites-available`.
4. Generate `/etc/nginx/acme/default.conf`.
5. Remove container-managed links from `/etc/nginx/sites-enabled`.
6. Link only non-HTTPS files for the initial Nginx configuration.
7. Run `nginx -t`.
8. Start Nginx in the background for ACME HTTP-01.
9. Run Certbot using:
   - webroot `/var/www/_letsencrypt`;
   - config directory `/etc/letsencrypt`;
   - stable lineage name from `LETSENCRYPT_CERT_NAME`;
   - the full domain list from `LETSENCRYPT_DOMAINS`;
   - `--expand`.
10. Verify that the expected `fullchain.pem` and `privkey.pem` files exist.
11. Link HTTPS files from `sites-available` into `sites-enabled`.
12. Run `nginx -t`.
13. Reload Nginx.
14. Start the automatic renewal loop only when `AUTO_RELOAD_CERTS=true`.

HTTP and HTTPS remain enabled after the final reload.

## Manual renewal

When automatic renewal is disabled:

```yaml
AUTO_RELOAD_CERTS: "false"
```

manual renewal is performed by recreating the container:

```bash
podman compose down
podman compose up -d
```

During startup, the container re-runs Certbot with the full desired `LETSENCRYPT_DOMAINS` list and reloads Nginx after synchronization.

## Automatic renewal

When enabled:

```yaml
AUTO_RELOAD_CERTS: "true"
CERT_RENEWAL_CHECK_INTERVAL: "24h"
```

The container runs a background loop that:

1. waits for the configured interval;
2. runs `certbot renew`;
3. lets Certbot decide whether renewal is necessary;
4. runs the deploy hook only when a certificate was actually renewed;
5. validates Nginx with `nginx -t`;
6. reloads Nginx with `nginx -s reload`.

The container does not need to restart to apply renewed certificates.

## Managed symlinks

`/etc/nginx/sites-available` contains operator-provided source files. The container only reads and validates them.

`/etc/nginx/sites-enabled` contains container-managed symlinks only. Do not mount this directory from the host.

Activation rules:

| Let's Encrypt           | File without `# https_site` | File with `# https_site`    |
| ----------------------- | --------------------------- | --------------------------- |
| Disabled                | Linked before Nginx starts. | Linked before Nginx starts. |
| Enabled, before Certbot | Linked.                     | Not linked.                 |
| Enabled, after Certbot  | Remains linked.             | Linked.                     |

## ACME configuration

When `LETSENCRYPT_ENABLED=true`, the container creates:

```text
/etc/nginx/acme/default.conf
```

Conceptual content:

```nginx
server {
    listen 80 default_server;
    listen [::]:80 default_server;

    server_name _;

    location ^~ /.well-known/acme-challenge/ {
        root /var/www/_letsencrypt;
        try_files $uri =404;
    }

    location / {
        return 404;
    }
}
```

This server handles:

```text
http://<domain>/.well-known/acme-challenge/<token>
```

## Required `nginx.conf` includes

The image-provided `nginx.conf` includes these paths inside the `http` block:

```nginx
include /etc/nginx/acme/*.conf;
include /etc/nginx/conf.d/*.conf;
include /etc/nginx/sites-enabled/*.conf;
```

The directories always exist, even when empty.

## Runtime dependencies

The image includes `certbot` and uses the `webroot` authenticator. It does not require:

- `certbot-nginx`;
- `cron`;
- `inotify-tools`;
- `envsubst`;
- temporary self-signed certificates;
- an additional supervisor only for certificate renewal.

## Operational contracts

1. Every file with active TLS directives must include `# https_site` before its first non-comment, non-blank directive.
2. `/etc/nginx/sites-available` is operator-managed and read-only from the container perspective.
3. `/etc/nginx/sites-enabled` is container-managed and must not be mounted from the host.
4. `/etc/letsencrypt` must be persisted.
5. Port `80/tcp` must be reachable for HTTP-01.
6. `LETSENCRYPT_DOMAINS` always represents the complete desired SAN set.
7. Automatic renewal reloads Nginx only after an effective Certbot renewal.
8. `CERT_RENEWAL_CHECK_INTERVAL` defaults to `24h`, supports `s`, `m`, `h`, and `d`, and must be at least `1h`.
