# Telegram summary of a nightly deployment, run after web-stack-smoke passed
# (OnSuccess=). Silent when the last nixos-upgrade changed nothing. Failures,
# an unconfirmed deployment included, alert separately (telegram-alert@).
# Executed by the Nix wrapper with an explicit PATH.
if [ -z "${TELEGRAM_BOT_TOKEN:-}" ] && [ -n "${TELEGRAM_ENV_FILE:-}" ]; then
  # shellcheck source=/dev/null
  . "${TELEGRAM_ENV_FILE}"
fi
[ -n "${TELEGRAM_BOT_TOKEN:-}" ] && [ -n "${TELEGRAM_CHAT_ID:-}" ] || {
  echo "telegram credentials missing" >&2
  exit 1
}
send() {
  printf 'url = "https://api.telegram.org/bot%s/sendMessage"\n' "${TELEGRAM_BOT_TOKEN}" |
    curl -fsS -m 20 -o /dev/null -K - \
      --data-urlencode "chat_id=${TELEGRAM_CHAT_ID}" \
      --data-urlencode "text=${1:0:4000}"
}
unit_log() { journalctl -o cat _SYSTEMD_INVOCATION_ID="$1" --no-pager; }

id=$(systemctl show -p InvocationID --value nixos-upgrade.service)
[ -n "$id" ] || exit 0
last=/var/lib/web-stack-report/last
[ "$(cat "$last" 2>/dev/null)" != "$id" ] || exit 0
log=$(unit_log "$id")
# "Activating <next> (previous: <prev>)" is printed by nixos-deploy.
line=$(grep -m1 '^Activating /nix/store/' <<<"$log" || true)
if [ -z "$line" ]; then
  echo "nothing deployed by the last nixos-upgrade"
  exit 0
fi
next=$(awk '{print $2}' <<<"$line")
prev=$(sed -E 's/.*\(previous: (.*)\)$/\1/' <<<"$line")
echo "$id" >"$last"

# nixos-upgrade succeeded, so the peer server confirmed this deployment; a
# later manual one may have replaced it since.
host=$(hostname)
if [ "$(readlink -f /run/current-system)" != "$next" ]; then
  send "ℹ️ ${host}: nightly deployment superseded by a later configuration. Current configuration passed smoke tests."
  echo "reported superseded deployment"
  exit 0
fi

# "service version" lines.
versions_of() {
  jq -r 'to_entries[] | "\(.key) \(.value.version)"' "$1/etc/web-stack/native.json" | LC_ALL=C sort
}
if [ -e "$prev/etc/web-stack/native.json" ]; then
  changed=$(LC_ALL=C join -a 1 -a 2 -e '-' -o '0,1.2,2.2' <(versions_of "$prev") <(versions_of "$next") |
    awk '$2 != $3 {
      if ($2 == "-") print "• " $1 ": (new) " $3
      else if ($3 == "-") print "• " $1 ": (removed)"
      else print "• " $1 ": " $2 " → " $3
    }')
  [ -n "$changed" ] || changed="• none"
else
  changed="• (no service list in the previous generation)"
fi
restarted=$({ grep -m1 '^restarting the following units:' <<<"$log" || true; } |
  grep -oE '[A-Za-z0-9_@.-]+\.service' |
  grep -vcE '^(systemd|dbus|home-manager|nixos)' || true)
closures=$(nix store diff-closures "$prev" "$next" 2>/dev/null | sed -E 's/\x1b\[[0-9;]*m//g' || true)
# Home Manager exposes opencode2 as opencode via a symlink. Report the
# upstream package once when both entries show a version change.
if grep -q '^opencode2: .* → ' <<<"$closures"; then
  closures=$(sed '/^opencode: .* → /d' <<<"$closures")
fi
packages=$(grep -c ': ' <<<"$closures" || true)
# Version changes only ("name: old → new"), not size-only rebuilds; first 15.
versions=$(grep '→' <<<"$closures" | sed -E 's/, [+-]?[0-9.]+ [KMG]?i?B$//; s/^/• /' | head -n 15 || true)
[ "$(grep -c '→' <<<"$closures" || true)" -le 15 ] || versions+=$'\n• …'
[ -n "$versions" ] || versions="• none"
smoke_id=$(systemctl show -p InvocationID --value web-stack-smoke.service)
hosts=0
[ -z "$smoke_id" ] || hosts=$(unit_log "$smoke_id" | grep -cE '^ok +[a-z0-9.-]+\.[a-z]+ -> [0-9]+' || true)

gen=$(readlink /nix/var/nix/profiles/system | sed -E 's/.*-([0-9]+)-link$/\1/')
send "✅ ${host}: nightly update deployed (generation ${gen})
Services:
${changed}
Units restarted: ${restarted}
Nix packages changed: ${packages}, versions:
${versions}
Smoke test passed (${hosts} public hosts checked)"
echo "reported deployment ${next}"
