# Generic example

This directory contains a generic runtime example for the Nginx WAF image.

## Files

```text
00-example/
├── compose.yaml
├── .env.example
├── conf.d/
├── snippets/
├── sites-available/
├── logs/
└── letsencrypt/
```

## Usage

```bash
cp .env.example .env
podman compose up -d
```

Edit `.env` and the files under `sites-available/` before using this in a real environment.

When `LETSENCRYPT_ENABLED=true`, make sure all domains in `LETSENCRYPT_DOMAINS` resolve to this host and port `80/tcp` is reachable from the internet.
