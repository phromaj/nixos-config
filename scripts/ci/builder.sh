# CI builder, reached through a restricted SSH key (see .woodpecker/ci.yaml).
# The key's forced command only accepts "<target> <commit>"; the commit is
# fetched from GitHub and built (or evaluated) here, natively.
# $allowed and $as_root are set above, along with
# use_declared_caches and uncached (nix-uncached.sh).
# shellcheck disable=SC2154 # prepended variables, listed above
read -r target rev rest <<<"${SSH_ORIGINAL_COMMAND:-}"
if ! [[ ${rev:-} =~ ^[0-9a-f]{40}$ ]] || [ -n "${rest:-}" ] || [[ " $allowed " != *" $target "* ]]; then
  echo "usage: <target> <commit>, target in: $allowed" >&2
  exit 2
fi
flake="git+ssh://git@github.com/example/nix-config?rev=$rev"
# No eval cache: parallel jobs on the same machine would fight over it.
nix=("${as_root[@]}" env "PATH=$PATH" nix --option accept-flake-config true --option eval-cache false)
case "$target" in
  checks) attr='checks.x86_64-linux.ci' ;;
  # The Mac is often asleep: evaluate it here; it builds itself every day and
  # keeps its current generation if that fails.
  macbook) attr='darwinConfigurations.macbook.system.drvPath' ;;
  *) attr="nixosConfigurations.$target.config.system.build.toplevel" ;;
esac
echo "$(hostname): $target at ${rev:0:7} ($attr)"
start=$SECONDS
if [ "$target" = macbook ]; then
  out=$("${nix[@]}" eval --raw "$flake#$attr")
  echo "evaluated: $out"
  exit 0
fi

host=$target
[ "$target" = checks ] && host=homeserver
use_declared_caches "$flake" "$host"
# Never compile here (nix-uncached.sh).
missing=()
uncached "$flake#$attr"
if [ "${#missing[@]}" -gt 0 ]; then
  echo "refusing to build packages missing from the binary caches:" >&2
  printf '  %s\n' "${missing[@]}" >&2
  echo "wait for the upstream cache, or declare its substituter in modules/general/nix.nix" >&2
  exit 1
fi

out=$("${nix[@]}" build --no-link --print-build-logs --print-out-paths "$flake#$attr")
echo "built: $out"
echo "done in $((SECONDS - start)) s"
