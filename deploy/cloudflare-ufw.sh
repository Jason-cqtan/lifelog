#!/usr/bin/env bash
# Run on the server as root: let only Cloudflare reach the web ports.
# Every site on this server is proxied by Cloudflare, so a direct connection
# to 80/443 from anywhere else is someone going around it. SSH and the proxy
# ports (22222, 8443) are not touched. Re-run it to pick up new Cloudflare
# ranges (https://www.cloudflare.com/ips/); ranges no longer listed are removed.
#
#   cloudflare-ufw.sh
set -euo pipefail
TAG=cloudflare

ranges=$( { curl -fsS https://www.cloudflare.com/ips-v4; echo; curl -fsS https://www.cloudflare.com/ips-v6; } | grep -E '^[0-9a-f.:]+/[0-9]+$')
[[ $(wc -l <<<"$ranges") -ge 10 ]] || { echo "unexpected Cloudflare range list" >&2; exit 1; }

# allow the current ranges first, so the sites never go dark in between
for r in $ranges; do
  ufw allow proto tcp from "$r" to any port 80,443 comment "$TAG" >/dev/null
done

# drop ranges Cloudflare no longer lists
ufw status | awk -v t="# $TAG" 'index($0, t) { print $(NF-2) }' | sort -u | while read -r r; do
  grep -qxF "$r" <<<"$ranges" || ufw delete allow proto tcp from "$r" to any port 80,443 >/dev/null
done

# and the open-to-everyone web rules (Cloudflare reaches the origin over TCP only)
for rule in 80/tcp 443/tcp 443/udp; do
  ufw delete allow "$rule" >/dev/null 2>&1 || true
done

echo "ufw: 80,443/tcp open to $(wc -l <<<"$ranges") Cloudflare ranges only"
