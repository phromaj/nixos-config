#!/usr/bin/env bash
# Woodpecker: build the commit on a machine. Usage: build.sh <host> <target>
set -euo pipefail
host=$1 target=$2
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
chmod 700 "$tmp"
printf '%s\n' "$CI_BUILDER_KEY" > "$tmp/builder"
chmod 600 "$tmp/builder"
cat > "$tmp/known_hosts" <<'KEYS'
100.64.0.1 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMBBXjgUw60igHtF5vY6QcI4oo7+wYwc2f6ISPoe2BKN
203.0.113.10 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHWK1wx/zKcMpTA+xesDMtOwo1qxJYKUjxozBXhGlJfL
KEYS
ssh -i "$tmp/builder" -o IdentitiesOnly=yes -o BatchMode=yes \
  -o UserKnownHostsFile="$tmp/known_hosts" -o StrictHostKeyChecking=yes \
  -o ServerAliveInterval=30 -o ServerAliveCountMax=4 \
  "alice@$host" "$target $CI_COMMIT_SHA"
