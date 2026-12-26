#!/usr/bin/env bash
# Run once Cloudflare is in front (orange cloud on): only Cloudflare may reach the website ports,
# so nobody can go around it. SSH stays open. Run again to refresh Cloudflare's address list.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Run with sudo"; exit 1; }
IPS=$( (curl -fsS https://www.cloudflare.com/ips-v4; echo; curl -fsS https://www.cloudflare.com/ips-v6) | grep -E '^[0-9a-f:.]+/[0-9]+$')
[ -n "$IPS" ] || { echo "Could not download Cloudflare's address list."; exit 1; }
ufw delete allow 80/tcp >/dev/null 2>&1 || true
ufw delete allow 443/tcp >/dev/null 2>&1 || true
for ip in $IPS; do ufw allow proto tcp from "$ip" to any port 80,443 comment cloudflare >/dev/null; done
ufw reload >/dev/null
echo "Done. Website ports now accept only Cloudflare ($(echo "$IPS" | wc -l) address ranges)."
