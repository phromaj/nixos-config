# Executed by the Nix wrapper with an explicit PATH; symlinked as
# nixos-deploy-confirm and nixos-deploy-rollback.
# Usage: nixos-deploy [--auto] [flake-ref#host] | nixos-deploy --rollback
state=/run/nixos-deploy-pending
profile=/nix/var/nix/profiles/system
gcroots=(/nix/var/nix/gcroots/nixos-deploy-next /nix/var/nix/gcroots/nixos-deploy-previous)
clear_pending() { rm -f "$state" "${gcroots[@]}"; }

exec 9>/run/lock/nixos-deploy.lock
case "$(basename "$0")" in
  nixos-deploy-confirm)
    if ! flock -w 5 9; then
      [ "${1:-}" = --auto ] && exit 0
      echo 'A deployment or rollback is running; retry.' >&2
      exit 1
    fi
    [ -f "$state" ] || exit 0
    if [ "${1:-}" = --auto ]; then
      [ "$(sed -n '3p' "$state")" = auto ] || exit 0
    fi
    [ "$(sed -n '4p' "$state")" = ready ] || exit 1
    next=$(sed -n '2p' "$state")
    [ "$(readlink -f /run/current-system)" = "$next" ] || exit 1
    [ "$(readlink -f "$profile")" = "$next" ] || exit 1
    systemctl stop nixos-deploy-rollback.timer
    clear_pending
    echo 'Deployment confirmed, rollback cancelled.'
    exit 0
    ;;
  nixos-deploy-rollback)
    flock 9
    [ -f "$state" ] || exit 0
    prev=$(sed -n '1p' "$state")
    nix-env -p "$profile" --set "$prev"
    # Clear the state even if the switch fails, or it blocks every later deployment.
    status=0
    timeout 120 "$prev/bin/switch-to-configuration" switch || status=$?
    clear_pending
    exit "$status"
    ;;
esac

mode=manual gen=
if [ "${1:-}" = --auto ]; then mode=auto; shift; fi
if [ "${1:-}" = --rollback ]; then gen=previous; shift; fi
ref="${1:-git+ssh://git@github.com/example/nix-config?ref=validated#$(uname -n)}"
flock -n 9 || { echo 'A deployment is already in progress.' >&2; exit 1; }
[ ! -e "$state" ] || { echo 'Confirm or cancel the previous deployment first.' >&2; exit 1; }

prev=$(readlink -f "$profile")
if [ -n "$gen" ]; then
  # Rollback: the newest generation older than the current one. Switching the
  # profile pointer (not adding a generation) lets repeated rollbacks go further back.
  cur=$(readlink "$profile" | sed -E 's/.*-([0-9]+)-link$/\1/')
  gen=
  while read -r n; do
    [ "$n" -lt "$cur" ] && gen=$n
  done < <(find /nix/var/nix/profiles -maxdepth 1 -name 'system-*-link' |
    sed -E 's/.*-([0-9]+)-link$/\1/' | sort -n)
  [ -n "$gen" ] || { echo 'No older generation to roll back to.' >&2; exit 1; }
  next=$(readlink -f "$profile-$gen-link")
  echo "Rolling back to generation $gen."
else
  # Build first. The persistent out-link roots the new closure against GC.
  next=$(nix build --refresh --print-out-paths --out-link "${gcroots[0]}" \
    "${ref%#*}#nixosConfigurations.${ref##*#}.config.system.build.toplevel")
fi
if [ "$next" = "$prev" ]; then
  rm -f "${gcroots[0]}"
  echo 'Configuration already active.'
  exit 0
fi
echo "Activating $next (previous: $prev)"
# Data first: a failed snapshot cancels the deployment (nothing changed yet).
if ! nixos-deploy-snapshot; then
  rm -f "${gcroots[0]}"
  echo 'Snapshot failed: deployment cancelled.' >&2
  exit 1
fi
ln -sfn "$prev" "${gcroots[1]}"
printf '%s\n%s\n%s\npreparing\n' "$prev" "$next" "$mode" > "$state"
chmod 600 "$state"
# Clean up an expired transient unit before reusing its name.
systemctl stop nixos-deploy-rollback.timer nixos-deploy-rollback.service 2>/dev/null || true
systemctl reset-failed nixos-deploy-rollback.service 2>/dev/null || true
rollback="$(dirname "$0")/nixos-deploy-rollback"
if ! systemd-run --collect --unit=nixos-deploy-rollback --on-active=180 --timer-property=AccuracySec=1s \
  --description='Rollback without external SSH confirmation' \
  "$rollback"; then
  clear_pending
  echo 'Could not arm the rollback: activation cancelled.' >&2
  exit 1
fi

# Bound activation so a stuck process cannot hold the rollback lock indefinitely.
if [ -n "$gen" ]; then activate=(nix-env -p "$profile" --switch-generation "$gen"); else activate=(nix-env -p "$profile" --set "$next"); fi
if ! "${activate[@]}" || ! timeout 120 "$next/bin/switch-to-configuration" switch; then
  echo 'Failed: rolling back now.' >&2
  systemctl stop nixos-deploy-rollback.timer || true
  # rollback takes the same lock; release it before invoking it.
  flock -u 9
  "$rollback"
  exit 1
fi
sed -i '$s/preparing/ready/' "$state"
if [ "$mode" = manual ]; then
  echo 'Deployed. Confirm from a NEW SSH connection before the timer runs out:'
  echo '  sudo nixos-deploy-confirm'
  exit 0
fi
# Automatic: the peer server confirms through a new SSH connection back
# (nixos-deploy-confirm takes the lock). The rollback also removes the state:
# only the new system still running means confirmed.
flock -u 9
for attempt in 1 2 3 4 5; do
  nixos-deploy-witness || true
  if [ ! -e "$state" ]; then
    [ "$(readlink -f /run/current-system)" = "$next" ] || break
    echo 'Confirmed by the peer server.'
    exit 0
  fi
  [ "$attempt" = 5 ] || sleep 20
done
echo 'Not confirmed by the peer server: the timer rolls back.' >&2
exit 1
