#!/usr/bin/env bash
# Run on the server as root: let only Cloudflare reach the web ports.
# Every site on this server is proxied by Cloudflare, so a direct connection
# to 80/443 from anywhere else is someone going around it. SSH and the proxy
# ports (22222, 8443) are not touched. Re-run it to pick up new Cloudflare
# ranges (https://www.cloudflare.com/ips/); ranges no longer listed are removed.
# cloudflare-ufw.timer runs it weekly; changes and warnings go to the journal
# (journalctl -u cloudflare-ufw).
#
# It also compares the list with Caddy's trusted_proxies (deploy/Caddyfile) and
# exits 1 when they differ, so the unit shows as failed: update the template
# and run `deploy.sh caddy` (the server copy is generated, not edited here).
#
#   cloudflare-ufw.sh
set -euo pipefail
TAG=cloudflare

ranges=$( { curl -fsS https://www.cloudflare.com/ips-v4; echo; curl -fsS https://www.cloudflare.com/ips-v6; } | grep -E '^[0-9a-f.:]+/[0-9]+$')
[[ $(wc -l <<<"$ranges") -ge 10 ]] || { echo "unexpected Cloudflare range list" >&2; exit 1; }

# allow the current ranges first, so the sites never go dark in between
for r in $ranges; do
  out=$(ufw allow proto tcp from "$r" to any port 80,443 comment "$TAG")
  grep -q Skipping <<<"$out" || echo "added $r"
done

# drop ranges Cloudflare no longer lists
ufw status | awk -v t="# $TAG" 'index($0, t) { print $(NF-2) }' | sort -u | while read -r r; do
  if ! grep -qxF "$r" <<<"$ranges"; then
    ufw delete allow proto tcp from "$r" to any port 80,443 >/dev/null
    echo "removed $r"
  fi
done

# and the open-to-everyone web rules (Cloudflare reaches the origin over TCP only)
for rule in 80/tcp 443/tcp 443/udp; do
  ufw delete allow "$rule" >/dev/null 2>&1 || true
done

echo "ufw: 80,443/tcp open to $(wc -l <<<"$ranges") Cloudflare ranges only"

caddy=$(awk '$1 == "trusted_proxies" && $2 == "static" { for (i = 3; i <= NF; i++) print $i }' /etc/caddy/Caddyfile | sort -u)
if [[ "$caddy" != "$(sort -u <<<"$ranges")" ]]; then
  echo "warning: Caddy's trusted_proxies differ from Cloudflare's list; update deploy/Caddyfile and run deploy.sh caddy" >&2
  diff <(echo "$caddy") <(sort -u <<<"$ranges") | grep '^[<>]' | sed 's/^</  only in Caddy:/; s/^>/  only at Cloudflare:/' >&2
  exit 1
fi
