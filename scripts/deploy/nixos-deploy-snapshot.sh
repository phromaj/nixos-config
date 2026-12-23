# Read-only btrfs snapshot of each data subvolume before an activation, so a
# new image's data migration can be undone too (deploy.snapshots).
# Prefixed by the Nix wrapper with: paths=(...) keep=N dest=/.snapshots
# Restore one app: stop its unit, then
#   cp -a --reflink=always /.snapshots/opt/<stamp>/<app>/. /opt/<app>/
# shellcheck disable=SC2154 # prepended variables, listed above
stamp=$(date +%Y%m%d-%H%M%S)
for path in "${paths[@]}"; do
  dir="$dest/$(basename "$path")"
  mkdir -p "$dir"
  btrfs subvolume snapshot -r "$path" "$dir/$stamp" >/dev/null
  echo "Snapshot: $dir/$stamp"
  # Keep the most recent $keep (names sort by date).
  find "$dir" -mindepth 1 -maxdepth 1 -type d | sort | head -n "-$keep" | while read -r old; do
    btrfs subvolume delete "$old" >/dev/null
  done
done
