# Example deployment

This directory provides a Podman Compose example for the Nginx WAF image. It exposes HTTP and HTTPS, proxies three virtual hosts to upstream applications, and can obtain and renew a Let's Encrypt certificate.

The configuration is a starting point, not a production-ready deployment. Replace all example domains, upstream addresses, and contact details before starting it.

## Directory layout

```text
example/
├── .env.example              # Runtime environment variable template
├── compose.yaml              # Podman Compose service definition
├── conf.d/
│   ├── 01_redirect_all.conf  # Redirects unmatched HTTP traffic to HTTPS
│   ├── maps.conf             # Shared Nginx maps
│   └── upstreams.conf        # Example upstream application addresses
├── snippets/
│   ├── proxy_common.conf     # Shared proxy headers and timeouts
│   ├── proxy_http.conf       # HTTP proxy settings
│   └── proxy_ws.conf         # WebSocket proxy settings
├── sites-available/
│   ├── admin.conf            # admin.example.com virtual host
│   ├── api.conf              # api.example.com virtual host
│   └── app.conf              # app.example.com virtual host
├── logs/                     # Nginx access and error logs
└── letsencrypt/              # Persisted Certbot account and certificate data
```

`sites-available` is mounted read-only and is managed by the operator. The container creates the corresponding links in `/etc/nginx/sites-enabled`; do not mount that directory.

## Prerequisites

- Podman and Podman Compose.
- Ports `80` and `443` available on the host.
- The WAF image built locally with the `nginx-waf:latest` tag, as referenced by `compose.yaml`.
- When using Let's Encrypt:
  - every configured domain resolves to the host running this container;
  - inbound port `80/tcp` is reachable from the public internet;
  - no other reverse proxy or service intercepts the HTTP-01 challenge.

Build the local image from the repository root:

```bash
podman build -t nginx-waf:latest -f Containerfile .
```

If you publish the image to a registry, update the `image` value in `compose.yaml` to use a pinned version, for example `docker.io/<namespace>/nginx-waf:0.1.0`.

## Configure the example

From this directory, create the environment file:

```bash
cp .env.example .env
```

Edit `.env` and choose one of the following modes.

### Let's Encrypt enabled

Set the following values:

```dotenv
LETSENCRYPT_ENABLED=true
LETSENCRYPT_EMAIL=admin@example.com
LETSENCRYPT_DOMAINS=app.example.com,api.example.com,admin.example.com
LETSENCRYPT_CERT_NAME=example.com
AUTO_RELOAD_CERTS=true
CERT_RENEWAL_CHECK_INTERVAL=24h
```

`LETSENCRYPT_DOMAINS` is the complete certificate SAN list, not an incremental list. `LETSENCRYPT_CERT_NAME` must match the certificate directory referenced by the site files, for example:

```nginx
ssl_certificate /etc/letsencrypt/live/example.com/fullchain.pem;
ssl_certificate_key /etc/letsencrypt/live/example.com/privkey.pem;
```

### Let's Encrypt disabled

To use certificates managed outside this container, set:

```dotenv
LETSENCRYPT_ENABLED=false
AUTO_RELOAD_CERTS=false
```

In this mode, every certificate referenced by `sites-available/*.conf` must already be present at its configured path before the container starts.

## Update the Nginx configuration

Before starting the service, replace the placeholder values in the provided files:

1. In `conf.d/upstreams.conf`, replace `10.10.10.22:8080`, `10.10.10.23:8080`, and `10.10.10.24:8080` with reachable backend addresses.
2. In `sites-available/app.conf`, `api.conf`, and `admin.conf`, replace the `server_name` values with your domains.
3. Update `ssl_certificate` and `ssl_certificate_key` paths when `LETSENCRYPT_CERT_NAME` differs from `example.com`.
4. Adapt the proxy locations, timeouts, request-size limits, and security headers to the requirements of each application.

Every site file containing active `ssl_certificate` or `ssl_certificate_key` directives must retain the `# https_site` marker before the first active TLS directive. The container uses it to exclude HTTPS sites during the initial ACME bootstrap and to enable them after the certificate is available.

`conf.d/01_redirect_all.conf` redirects unmatched HTTP traffic to HTTPS. Adjust or remove it if your deployment must serve plain HTTP traffic.

## Start and inspect

Start the service from this directory:

```bash
podman compose up -d
```

Inspect the container and logs:

```bash
podman compose ps
podman compose logs -f waf
```

Nginx logs are persisted under `./logs/`, and Let's Encrypt data is persisted under `./letsencrypt/`.

To validate configuration changes, recreate the service:

```bash
podman compose up -d --force-recreate
```

Stop the example without removing persisted certificates or logs:

```bash
podman compose down
```

## Security note

The image configures ModSecurity in `DetectionOnly` mode by default. Review WAF logs and tune the OWASP CRS rules for your applications before enabling blocking mode.
