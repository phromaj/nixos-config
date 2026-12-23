#!/usr/bin/env bash
# Smoke tests for the native web stack. Read-only: never mutates state.
#
# Usage:
#   sudo web-stack-smoke
#
# Checks, in order:
#   1. native units and their local HTTP endpoints
#   2. Caddy upstreams and public HTTPS hosts
set -euo pipefail

fail=0
note() { echo "ok   $*"; }
bad() { echo "FAIL $*" >&2; fail=1; }
# Take one snapshot so every check uses the same generation's endpoints.
registry=$(jq -er 'to_entries[] | [.key, .value.unit, .value.url] | @tsv' /etc/web-stack/native.json)
declare -A urls
while IFS=$'\t' read -r svc _ unit_url; do
  urls[$svc]=$unit_url
done <<<"$registry"

echo "==> native services"
deadline=$((SECONDS + 240))
while IFS=$'\t' read -r svc unit url; do
  until systemctl is-active --quiet "$unit" && { [ -z "$url" ] || curl -fsS -m 5 -o /dev/null "$url"; }; do
    if [ "$SECONDS" -ge "$deadline" ]; then break; fi
    sleep 5
  done
  if systemctl is-active --quiet "$unit"; then note "$svc $unit"; else bad "$svc $unit not active"; fi
  [ -n "$url" ] || continue
  if curl -fsS -m 5 -o /dev/null "$url"; then note "$svc $url"; else bad "$svc $url"; fi
done <<<"$registry"

echo "==> application identity"
# A redirect to another application's login page must not count as healthy.
if curl -fsS -m 5 "${urls[woodpecker-server]}" | jq -e '.version | type == "string"' >/dev/null; then
  note "woodpecker version API"
else
  bad "woodpecker version API returned another app or an invalid response"
fi
if curl -fsSL -m 10 "${urls[paperless]}" | grep -i 'Paperless' >/dev/null; then
  note "paperless login page"
else
  bad "paperless endpoint did not return Paperless"
fi

echo "==> Caddy upstreams"
while read -r up; do
  code=$(curl -sS -m 5 -o /dev/null -w '%{http_code}' "http://${up}/" || true)
  case "$code" in
    2??|3??|401|403) note "caddy upstream ${up} -> ${code}" ;;
    *) bad "caddy upstream ${up} -> ${code}" ;;
  esac
done < <(grep -oE 'reverse_proxy [a-z0-9._-]+:[0-9]+' "${CADDYFILE:?}" | awk '{print $2}' | sort -u)

echo "==> public HTTPS"
check_https() {
  local host="$1" code
  if ! getent hosts "${host}" >/dev/null 2>&1; then
    bad "${host} has no DNS record"
    return
  fi
  code="$(curl -sS -o /dev/null -w '%{http_code}' -m 20 "https://${host}/" 2>/dev/null || true)"
  case "${code}" in
    200|301|302|307|401) note "${host} -> ${code}" ;;
    *) bad "${host} -> ${code}" ;;
  esac
}
while read -r host; do
  check_https "$host"
done < <(grep -oE '^[a-z0-9.-]+\.example\.com' "${CADDYFILE:?}" | sort -u)

echo "==> SSO bypass regression"
for uri in "/x/configure/" "/x/manifest.json" "/x/assets/" "/x/stream/x"; do
  code=$(curl -sS -m 5 -o /dev/null -w '%{http_code}' \
    -H "X-Forwarded-Uri: ${uri}" -H 'X-Forwarded-Host: monitor.example.com' \
    -H 'X-Forwarded-Proto: https' -H 'X-Forwarded-Method: GET' \
    http://127.0.0.1:4180/oauth2/auth || true)
  if [ "${code}" = "401" ]; then
    note "oauth2 anonymous ${uri} -> 401"
  else
    bad "oauth2 anonymous ${uri} -> ${code:-?} (expected 401: SSO bypass)"
  fi
done
if [ -n "${OPT_DIRS:-}" ]; then
  echo "==> /opt holds only declared state"
  for d in /opt/*/; do
    d="$(basename "${d}")"
    case " ${OPT_DIRS} " in
      *" ${d} "*) ;;
      *) bad "/opt/${d}: used by no declaration (leftover?)" ;;
    esac
  done
fi

[ "${fail}" -eq 0 ] || {
  echo "SMOKE TESTS FAILED" >&2
  exit 1
}
echo "SMOKE TESTS PASSED"
