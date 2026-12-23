# nx: Nix commands for this machine. Prepended by modules/services/nx.nix:
# host, kind, targets (NixOS servers), remote (GitHub flake URL), repo (local
# checkout, option nx.repo). Kinds: nixos (server deployed from GitHub),
# nixos-local (NixOS rebuilt from its checkout) and darwin.
# shellcheck disable=SC2154 # prepended variables, listed above
rebuilder=nixos-rebuild
cfg="nixosConfigurations.$host"
sys_attr="$cfg.config.system.build.toplevel"
if [ "$kind" = darwin ]; then
  rebuilder=darwin-rebuild
  cfg="darwinConfigurations.$host"
  sys_attr="$cfg.system"
fi
profile=/nix/var/nix/profiles/system

usage() {
  local confirm=
  [ "$kind" != nixos ] || confirm=$'\n  confirm              confirm a deployment (from a NEW SSH connection)'
  cat <<EOF
nx: Nix commands for $host ($kind)
  rebuild [ref]        apply the config ($( [ "$kind" = nixos ] && echo 'GitHub validated by default' || echo 'local repo, after pulling main'))
  rollback             go back to the previous generation$confirm
  changes [ref]        what rebuild would change, without applying it
  generations          list the system generations
  deployed             running system vs main / validated / local repo
  cached <pkg>...      is a binary of nixpkgs attribute <pkg> in a cache?
  deploy <host> [ref]  deploy a NixOS host remotely and confirm it (validated by default)
  cd                   go to the repo (fish function)
Hosts: $targets
EOF
}

link_date() { date -d "@$(stat -c %Y "$1")" '+%Y-%m-%d %H:%M'; } # the symlink itself

current_gen() { readlink "$profile" | sed -E 's/.*-([0-9]+)-link$/\1/'; }

# Flake to build for this host: the local repo where it is edited, GitHub on
# the servers. An explicit ref is always a GitHub branch/tag/commit.
source_ref() {
  if [ -n "${1:-}" ]; then echo "$remote?ref=$1"
  elif [ "$kind" != nixos ]; then echo "$repo"
  else echo "$remote?ref=validated"
  fi
}

# Fast-forwards the checkout to origin/main when it is on main.
pull_main() {
  local branch
  branch=$(git -C "$repo" symbolic-ref --short -q HEAD || true)
  if [ "$branch" != main ]; then
    echo "nx: $repo is on '${branch:-a detached HEAD}', not main: not pulling." >&2
    return 0
  fi
  echo "Pulling origin/main into $repo..." >&2
  git -C "$repo" pull --ff-only --quiet origin main
}

# outPath of this host's system for flake $1. Evaluating a system takes ~30 s,
# so results are cached per commit $2 (a commit fixes the flake and its lock);
# without a commit (uncommitted changes) it is always evaluated.
cache="${XDG_CACHE_HOME:-$HOME/.cache}/nx"
eval_system() {
  local file="$cache/$host-$2" out
  if [ -n "$2" ] && [ -s "$file" ]; then cat "$file"; return; fi
  out=$(nix eval --raw "$1#$sys_attr.outPath" 2>/dev/null) || return 1
  if [ -n "$2" ]; then mkdir -p "$cache" && printf '%s\n' "$out" >"$file"; fi
  echo "$out"
}

need_target() {
  case " $targets " in *" $1 "*) ;; *)
    echo "nx: unknown NixOS host '$1' (hosts: $targets)" >&2; exit 2 ;;
  esac
}

confirm_hint() {
  if [ -e /run/nixos-deploy-pending ]; then
    echo
    echo "Confirm within 180 s from a NEW SSH connection: nx confirm"
    echo "(or from another machine: ssh $host sudo nixos-deploy-confirm)"
  fi
}

cmd="${1:-help}"
[ $# -gt 0 ] && shift
case "$cmd" in
  rebuild | switch)
    if [ "$kind" != nixos ]; then
      [ -z "${1:-}" ] || { echo "nx: on $host, rebuild uses the local repo (no ref)." >&2; exit 2; }
      pull_main
      exec sudo "$rebuilder" switch --flake "$repo#$host"
    fi
    sudo nixos-deploy "$(source_ref "${1:-}")#$host"
    confirm_hint
    ;;

  rollback)
    [ "$kind" = nixos ] || exec sudo "$rebuilder" switch --rollback
    sudo nixos-deploy --rollback
    confirm_hint
    ;;

  confirm)
    [ "$kind" = nixos ] || { echo "nx: nothing to confirm on $host." >&2; exit 2; }
    exec sudo nixos-deploy-confirm
    ;;

  changes | diff)
    ref=$(source_ref "${1:-}")
    echo "Building $ref#$host (nothing is applied)..." >&2
    next=$(nix build --no-link --print-out-paths "$ref#$sys_attr")
    if [ "$next" = "$(readlink -f /run/current-system)" ]; then
      echo 'No changes: this configuration is already running.'
    else
      nix store diff-closures /run/current-system "$next"
    fi
    ;;

  generations | gens)
    # Read the links directly: nix-env --list-generations needs root on macOS.
    cur=$(current_gen)
    for n in $(find /nix/var/nix/profiles -maxdepth 1 -name 'system-*-link' |
      sed -E 's/.*-([0-9]+)-link$/\1/' | sort -n); do
      printf '%5s  %s%s\n' "$n" "$(link_date "$profile-$n-link")" "$( [ "$n" = "$cur" ] && echo '  (current)')"
    done
    ;;

  deployed | status)
    cur=$(readlink -f /run/current-system)
    gen=$(current_gen)
    echo "$host: generation $gen, created $(link_date "$profile-$gen-link")"
    if [ ! -d "$repo/.git" ]; then
      echo "  (no repo at $repo)"
    else
      labels=() refs=() keys=() descs=()
      add() { labels+=("$1") refs+=("$2") keys+=("$3") descs+=("$4"); }
      # nixos-local follows only its checkout, which libgit2 cannot read.
      if [ "$kind" != nixos-local ]; then
        git -C "$repo" fetch -q origin 2>/dev/null || echo '  warning: git fetch failed, showing the last known branches'
        for b in main validated; do
          rev=$(git -C "$repo" rev-parse -q --verify "origin/$b") || continue
          add "$b" "git+file://$repo?rev=$rev" "$rev" "${rev:0:7} $(git -C "$repo" log -1 --format=%s "$rev" | cut -c1-50)"
        done
      fi
      if [ "$kind" != nixos ]; then
        dirty=$(git -C "$repo" status --porcelain | wc -l | tr -d ' ')
        rev=$(git -C "$repo" rev-parse HEAD)
        if [ "$dirty" -gt 0 ]; then
          add local "$repo" "" "${rev:0:7} + $dirty modified file(s)"
        else
          add local "$repo" "$rev" "${rev:0:7}"
        fi
      fi
      # Each distinct commit once, all in parallel.
      tmp=$(mktemp -d)
      trap 'rm -rf "$tmp"' EXIT
      declare -A started=()
      for i in "${!labels[@]}"; do
        k=${keys[i]:-dirty}
        [ -z "${started[$k]:-}" ] || continue
        started[$k]=1
        { eval_system "${refs[i]}" "${keys[i]}" || true; } >"$tmp/$k" &
      done
      wait
      for i in "${!labels[@]}"; do
        out=$(cat "$tmp/${keys[i]:-dirty}")
        if [ -z "$out" ]; then status='? evaluation failed'
        elif [ "$out" = "$cur" ]; then status='✓ running'
        else status='✗ not running'
        fi
        printf '  %-10s %s  %s\n' "${labels[i]}" "${descs[i]}" "$status"
      done
      find "$cache" -type f -mtime +30 -delete 2>/dev/null || true
    fi
    if [ "$kind" = darwin ]; then
      log=/var/log/nix-config-upgrade.log
      last=$(sed -n 's/^== //p' "$log" 2>/dev/null | tail -n 1 || true)
      echo "  auto-upgrade: last run ${last:-never} (log: $log)"
    elif [ "$kind" = nixos-local ]; then
      echo '  auto-upgrade: none (nx rebuild applies the local repo)'
    else
      { read -r result; read -r last; } < <(systemctl show --value -p Result -p ExecMainStartTimestamp nixos-upgrade.service)
      echo "  auto-upgrade: ${result:-unknown}, last run ${last:-never}"
      [ ! -e /run/nixos-deploy-pending ] || echo '  a deployment is waiting for confirmation: nx confirm'
    fi
    ;;

  cached)
    [ $# -gt 0 ] || { echo 'usage: nx cached <nixpkgs attribute>...' >&2; exit 2; }
    read -r -a caches <<<"$(nix config show substituters)"
    # One evaluation for every package, then each package's caches in parallel.
    names=$(printf '"%s" ' "$@")
    # shellcheck disable=SC2016 # Nix's ${...}, not the shell's
    apply='pkgs: builtins.concatStringsSep "\n" (map (n: let
      r = builtins.tryEval (pkgs.lib.attrByPath (pkgs.lib.splitString "." n) { outPath = ""; } pkgs).outPath;
    in if r.success then r.value else "") [ '"$names"' ])'
    paths=$(nix eval --raw "$repo#$cfg.pkgs" --apply "$apply")
    mapfile -t paths <<<"$paths"
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    for i in "${!paths[@]}"; do
      [ -n "${paths[i]}" ] || continue
      for j in "${!caches[@]}"; do
        nix path-info --store "${caches[j]}" "${paths[i]}" >/dev/null 2>&1 && touch "$tmp/$i-$j" &
      done
    done
    wait
    args=("$@")
    for i in "${!args[@]}"; do
      p=${args[i]}
      path=${paths[i]:-}
      found=
      for j in "${!caches[@]}"; do
        if [ -e "$tmp/$i-$j" ]; then found=${caches[j]}; break; fi
      done
      if [ -z "$path" ]; then echo "$p: no such package"
      elif [ -n "$found" ]; then echo "$p: ✓ binary on $found ($path)"
      elif [ -e "$path" ]; then echo "$p: ✓ already in the local store (not in any cache)"
      else echo "$p: ✗ NOT cached, it would compile locally ($path)"
      fi
    done
    ;;

  deploy)
    target="${1:-}"
    [ -n "$target" ] || { echo 'usage: nx deploy <host> [ref]' >&2; exit 2; }
    need_target "$target"
    ref="${2:-validated}"
    if [ "$target" = "$host" ]; then exec "$0" rebuild "$ref"; fi
    # New, unshared connections: the confirmation must prove the network works.
    ssh_new=(ssh -o ControlMaster=no -o ControlPath=none)
    # A restricted key (forced command, e.g. the servers' mutual confirm key)
    # would run that command instead and report success without deploying.
    if [ "$("${ssh_new[@]}" "$target" echo nx-shell 2>/dev/null)" != nx-shell ]; then
      # The other server's key may only start the nightly upgrade (validated),
      # which the peer confirms itself (modules/services/deploy.nix).
      if [ "$ref" = validated ]; then
        echo "→ $target: starting its upgrade to validated (peer key)"
        exec "${ssh_new[@]}" "$target" deploy
      fi
      echo "nx: no shell on $target from $host (restricted SSH key): only 'nx deploy $target' (validated) works from here" >&2
      exit 1
    fi
    echo "→ $target: deploying $ref"
    # Single quotes: the remote login shell is fish.
    "${ssh_new[@]}" -t "$target" sudo nixos-deploy "'$remote?ref=$ref#$target'"
    if "${ssh_new[@]}" "$target" test -e /run/nixos-deploy-pending; then
      echo "→ $target: confirming from a new SSH connection"
      "${ssh_new[@]}" "$target" sudo nixos-deploy-confirm
    else
      status=$?
      # Only test(1) returning 1 means no confirmation is pending.
      if [ "$status" -ne 1 ]; then
        echo "nx: could not verify deployment on $target" >&2
        exit "$status"
      fi
    fi
    ;;

  cd)
    echo "$repo"
    echo 'nx cd: needs the fish function (cd changes the calling shell).' >&2
    ;;

  help | -h | --help) usage ;;
  *) usage >&2; exit 2 ;;
esac
