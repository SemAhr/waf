# Let’s Encrypt (Certbot + nginx, webroot)

> **Scope**: Debian/RHEL + nginx. ACME HTTP-01 challenge via a shared webroot. Works whether your nginx is distro-provided or compiled from source.

---

## ✅ Prerequisites

* A/AAAA DNS records for each hostname → point to this server.
* Port **80/tcp** reachable from the internet (provider firewall + OS firewall: UFW/firewalld).
* nginx running and listening on `:80` (at least for ACME path).
* Certbot installed (no need for the nginx plugin when using `--webroot`).

### Install packages

**Debian/Ubuntu (`apt`)**

```bash
sudo apt update
sudo apt install -y nginx certbot
```

**RHEL/Rocky/Alma/Fedora (`dnf`)**

```bash
# RHEL-compatible distros commonly need EPEL for certbot
sudo dnf install -y epel-release || true
sudo dnf install -y nginx certbot
```

> If your organization uses Red Hat repositories only, enable the appropriate repo that provides `certbot` instead of EPEL.

---

## 1) One-time setup (shared webroot + catch‑all on :80)

```bash
# Create a shared ACME webroot for all domains
sudo mkdir -p /var/www/_letsencrypt/.well-known/acme-challenge
```

Set ownership according to your nginx worker user:

```bash
# Debian/Ubuntu
sudo chown -R www-data:www-data /var/www/_letsencrypt

# RHEL/Rocky/Alma/Fedora
sudo chown -R nginx:nginx /var/www/_letsencrypt
```

Open port 80 in the OS firewall if needed:

```bash
# Debian/Ubuntu with UFW
sudo ufw allow 80/tcp || true

# RHEL/Rocky/Alma/Fedora with firewalld
sudo firewall-cmd --permanent --add-service=http || true
sudo firewall-cmd --reload || true
```

Create a **catch‑all** server for `:80` that both serves ACME files and redirects everything else to HTTPS.

```nginx
# /etc/nginx/conf.d/00-redirect-all.conf
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;

    # ACME challenges for any host
    location ^~ /.well-known/acme-challenge/ {
        root /var/www/_letsencrypt;
        default_type "text/plain";
        try_files $uri =404;
    }

    # Global HTTP→HTTPS redirect (keeps method)
    location / { return 308 https://$host$request_uri; }
}
```

Apply and verify:

```bash
sudo nginx -t && sudo systemctl reload nginx
sudo ss -ltnp '( sport = :80 )'   # should show nginx listening on :80

# Smoke test (should not be 000/connection refused).
# Run only the command that matches your distro:

# Debian/Ubuntu
sudo -u www-data sh -c 'echo ok > /var/www/_letsencrypt/.well-known/acme-challenge/ping'

# RHEL/Rocky/Alma/Fedora
sudo -u nginx sh -c 'echo ok > /var/www/_letsencrypt/.well-known/acme-challenge/ping'

curl -I http://YOURDOMAIN/.well-known/acme-challenge/ping
```

> If you proxy via Cloudflare: set the record to **DNS only** (grey cloud) during issuance if challenges fail.

---

## 2) Issue the first certificate (single domain or small set)

**Minimal example (single apex):**

```bash
sudo certbot certonly --webroot -w /var/www/_letsencrypt \
  -d domain.com \
  --agree-tos -m you@example.com --no-eff-email
```

**Result paths (by lineage name = first -d unless overridden):**

* `/etc/letsencrypt/live/domain.com/fullchain.pem`
* `/etc/letsencrypt/live/domain.com/privkey.pem`

Wire into your `:443` server blocks and reload nginx.

```nginx
server {
  listen 443 ssl http2;
  server_name domain.com;

  ssl_certificate     /etc/letsencrypt/live/domain.com/fullchain.pem;
  ssl_certificate_key /etc/letsencrypt/live/domain.com/privkey.pem;
  ssl_trusted_certificate /etc/letsencrypt/live/domain.com/chain.pem;

  # ... your app locations ...
}
```

---

## 3) Expand an existing certificate with `--expand` (add more subdomains)

Use `--expand` when you already have a certificate lineage, for example `/etc/letsencrypt/live/domain.com/`, and you want to add more hostnames while keeping the same nginx certificate paths.

> You don’t “append” to a cert in-place; Certbot **re-issues** the certificate. The important part is keeping the same **lineage** with `--cert-name domain.com`, so nginx can keep using `/etc/letsencrypt/live/domain.com/fullchain.pem` and `/etc/letsencrypt/live/domain.com/privkey.pem`.

### Step 1: check the current names in the certificate

```bash
sudo certbot certificates
```

Look for the existing certificate and note:

* **Certificate Name**: the value to pass to `--cert-name`
* **Domains**: all current SANs you probably want to keep

### Step 2: re-run Certbot with `--expand`

List **all** domains that should remain on the certificate: existing names + new names.

```bash
sudo certbot certonly --webroot -w /var/www/_letsencrypt \
  --cert-name domain.com --expand \
  -d domain.com \
  -d sub_1.domain.com \
  -d sub_2.domain.com \
  -d sub_3.domain.com
```

### Step 3: reload nginx

After success, the symlinks in `/etc/letsencrypt/live/domain.com/` point to the newly issued cert.

```bash
sudo nginx -t && sudo systemctl reload nginx
```

**Important notes**

* Include **all** prior names you want to keep + the new ones.
* If you omit an old `-d`, it may be removed from the renewed certificate.
* Keep `--cert-name domain.com` to avoid changing nginx TLS paths.
* `--expand` is for adding names to an existing lineage. If you want separate certs per subdomain, issue them individually with different cert names and point each TLS server block to its own `live/<name>/` directory.

---

## 4) Renewals & automation

* Cert validity: 90 days.
* Debian/RHEL packages usually install a `certbot.timer` to auto-renew. Verify:

```bash
systemctl status certbot.timer
sudo certbot renew --dry-run
```

Reload nginx automatically on renewal:

```bash
sudo tee /etc/letsencrypt/renewal-hooks/deploy/reload-nginx.sh >/dev/null <<'EOF'
#!/bin/sh
systemctl reload nginx
EOF
sudo chmod +x /etc/letsencrypt/renewal-hooks/deploy/reload-nginx.sh
```

**Wildcard option** (many subdomains, no port‑80 dependency): use DNS‑01 with a provider plugin (e.g., Cloudflare). Replace `--webroot` with `--dns-<provider>` and request `-d '*.domain.com' -d domain.com`.

---

## 5) Troubleshooting quicklist

* **Connection refused on 80**: nginx not listening, OS/provider firewall closed, or wrong IP in DNS.
* **404 on challenge**: wrong `root` for `/.well-known/acme-challenge/` or missing `try_files`.
* **Cloudflare orange cloud**: proxy may block/alter challenge; flip to grey (DNS only) temporarily.
* **Too many attempts**: hit rate limits → wait or use staging CA: `--test-cert`.
* **Conflicting vhosts on :80**: ensure *every* `server { listen 80; }` serves the ACME location or remove them, keeping only the catch‑all.

---

## 6) Rate limits (summary)

* **Duplicate certs** (exact same SAN set): max **5 per 7 days**.
* **Certificates per registered domain** (e.g., `domain.com`): max **50 per 7 days**.
* **Failed validations**: typically **5 per hour** per hostname/account.
* Renewals via ARI (if your client uses it) can be exempt from some limits.

---

## 7) Operational checklist (tick as you go)

* [ ] DNS A/AAAA set for all hostnames
* [ ] Port 80 reachable (provider firewall + UFW/firewalld)
* [ ] Catch‑all `00-redirect-all.conf` loaded
* [ ] `curl` test to ACME path returns 200/308
* [ ] First issuance OK
* [ ] TLS vhosts point to `/live/domain.com/`
* [ ] Renewal dry‑run OK + nginx reload hook in place

---

## Glossary (commands, flags, and config explained)

### Certbot flags

* **`certonly`**: Obtain/renew a certificate **without** touching your webserver config.
* **`--webroot -w /path`**: Use the given directory to place ACME challenge files (`/.well-known/acme-challenge/`). Let’s Encrypt must be able to fetch them over HTTP.
* **`-d NAME`**: Add a Subject Alternative Name (SAN). Specify **one `-d` per hostname**.
* **`--cert-name NAME`**: Target an existing **lineage** (directory under `/etc/letsencrypt/live/`). Keeps nginx paths stable.
* **`--expand`**: Re‑issue the cert including the union of current SANs + new `-d` names. (You still need to list **all** desired domains.)
* **`--agree-tos`**: Accept Let’s Encrypt Subscriber Agreement.
* **`-m EMAIL`**: Registration/notification email.
* **`--no-eff-email`**: Don’t share email with EFF.
* **`--test-cert`**: Use the staging CA (very high rate limits, not trusted by browsers). For dry runs.

### Helpful commands

* **`certbot certificates`**: List installed certificates, domains (SANs), expiry date, and lineage paths.
* **`certbot renew --dry-run`**: Simulate renewals to verify timers/hooks.
* **`systemctl reload nginx`**: Reload nginx to pick up renewed certs (no downtime).
* **`ss -ltnp '( sport = :80 )'`**: Confirm something is listening on port 80 (should be nginx during webroot issuance).
* **`curl -I http://HOST/.well-known/acme-challenge/ping`**: Validate reachability of the ACME path.

### nginx bits

* **`listen 80 default_server;`**: Make this vhost match requests that don’t match any more-specific server_name.
* **`server_name _;`**: Conventional wildcard/catch‑all server name.
* **`location ^~ /.well-known/acme-challenge/`**: Exact prefix match for ACME files; serves from the shared webroot.
* **`return 308 https://$host$request_uri;`**: Permanent redirect to HTTPS while preserving request method.
* **`ssl_certificate / ssl_certificate_key`**: Paths to the fullchain and private key in `/etc/letsencrypt/live/<lineage>/`.
* **`ssl_trusted_certificate`**: Optional; supplies the issuer chain for OCSP stapling.

---

## Notes & tweaks

* Prefer **ECDSA** keys (default on newer Certbot): smaller, faster TLS handshakes.
* If you must stop nginx: `systemctl stop nginx && certbot certonly --standalone ... && systemctl start nginx` (requires 80 open).
* For many subdomains consider a **wildcard** with DNS‑01 to avoid constant re‑issues.

---

### Your latest update command (snapshot)

```
sudo certbot certonly --webroot -w /var/www/_letsencrypt --cert-name domain.com --expand \
  -d redis-insigth.domain.com -d ccolon-mobile.domain.com -d ccolon-web.domain.com \
  -d gitlab.domain.com -d minio.domain.com -d minio-console.domain.com -d domain.com
```

> Edit the domain list above in-place and re-run when you need more SANs. Keep the `--cert-name domain.com` to avoid changing your nginx TLS paths.
