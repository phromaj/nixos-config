# Executed on homeserver with nix-uncached.sh prepended and a declared PATH.
# Update agents daily. On Sundays try the other inputs together, splitting
# failed batches until only the individual blocked inputs remain.
retry_file="${STATE_DIRECTORY:?}/held-inputs"
mode=agents
if [ "$(date +%u)" = 7 ]; then
  mode=full
elif [ -s "$retry_file" ]; then
  mode="agents, retry"
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git clone -q --depth 1 "$REMOTE" "$work/repo"
cd "$work/repo" || exit
base=(nix --option accept-flake-config true)

servers_uncached() {
  local host failed=0
  missing=()
  for host in ${SERVERS:-homeserver vps}; do
    # shellcheck disable=SC2034 # read by the prepended functions
    nix=("${base[@]}")
    if ! use_declared_caches . "$host" || ! uncached ".#nixosConfigurations.$host.config.system.build.toplevel"; then
      echo "$host evaluation failed" >&2
      failed=1
    fi
  done
  if [ "${#missing[@]}" -gt 0 ]; then
    printf '%s\n' "${missing[@]}" | LC_ALL=C sort -u >"$1"
  else
    : >"$1"
  fi
  return "$failed"
}

held=()
retry=()
try_update() {
  local reason="" half
  local -a added
  [ "$#" -gt 0 ] || return 0
  cp flake.lock "$work/previous.lock"
  if ! nix flake update "$@"; then
    reason="input update failed"
  elif git diff --no-index --quiet "$work/previous.lock" flake.lock; then
    return 0
  elif ! servers_uncached "$work/after"; then
    reason="evaluation failed"
  else
    mapfile -t added < <(LC_ALL=C comm -13 "$work/before" "$work/after")
    [ "${#added[@]}" -eq 0 ] || reason="${added[*]}"
  fi
  if [ -n "$reason" ]; then
    cp "$work/previous.lock" flake.lock
    if [ "$#" -gt 1 ]; then
      half=$(($# / 2))
      try_update "${@:1:half}"
      try_update "${@:half+1}"
    else
      echo "$1 held back: $reason"
      held+=("$1 ($reason)")
      retry+=("$1")
    fi
  else
    cp "$work/after" "$work/before"
  fi
}

servers_uncached "$work/before"
try_update llm-agents
if [ "$mode" != agents ]; then
  # Only retry names still present in the flake.
  jq -r '.nodes.root.inputs | keys[] | select(. != "llm-agents")' flake.lock >"$work/inputs"
  if [ "$mode" = full ]; then
    mapfile -t inputs <"$work/inputs"
  else
    mapfile -t inputs < <(grep -Fxf "$retry_file" "$work/inputs")
  fi
  try_update "${inputs[@]}"
fi
save_retries() {
  printf '%s\n' "${retry[@]}" >"$retry_file.tmp"
  if [ "${#retry[@]}" -eq 0 ]; then : >"$retry_file.tmp"; fi
  mv "$retry_file.tmp" "$retry_file"
}
git add flake.lock
if git diff --cached --quiet; then
  save_retries
  echo "no update ($mode)"
  exit 0
fi
message="Update dependencies ($mode)"
[ "${#held[@]}" -eq 0 ] || message+=$'\n\nHeld back, not cached yet:\n'"$(printf -- '- %s\n' "${held[@]}")"
git -c user.name='nix-config (homeserver)' -c user.email='alice@homeserver' commit -q -m "$message"
git push -q "$REMOTE" HEAD:refs/heads/main
save_retries
echo "pushed $(git rev-parse --short HEAD) ($mode)"
