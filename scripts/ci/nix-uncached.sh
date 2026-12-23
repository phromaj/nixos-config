# Cache checks shared by services/ci/builder.nix and services/ci/publish.nix
# (prepended by Nix). Both use the nix command line in the array "nix".

# use_declared_caches <flake> <host>: substitute from the binary caches the
# tested flake declares for <host>, not only those of the generation running
# here, so a commit adding a cache is checked with it.
use_declared_caches() {
  local settings
  local -a values
  settings=$("${nix[@]}" eval --raw "$1#nixosConfigurations.$2.config.nix.settings" \
    --apply 's: toString ((s.substituters or []) ++ (s.extra-substituters or []))
      + "\n" + toString ((s.trusted-public-keys or []) ++ (s.extra-trusted-public-keys or []))') || return 1
  mapfile -t values <<<"$settings"
  nix+=(--option extra-substituters "${values[0]}" --option extra-trusted-public-keys "${values[1]:-}")
}

# uncached <installable>: append to the array "missing" the packages building
# <installable> would compile. Whatever is not in a cache must be configuration
# glue, i.e. no download and no source tree: a source that is a single script
# file (replaceVars, builders...) is glue, even when a nightly garbage
# collection dropped its last build. Our own source builds are listed by name,
# and so are the Python tools that embed Nix's path, rebuilt with Determinate
# Nix (nothing compiled): nix-update, nixos-rebuild-ng and systemd-boot (NixOS's boot
# loader installer script). Fails when <installable> does not evaluate.
# next-prompt is shipped JavaScript; Rex is a prebuilt binary repackaged for NixOS.
own_sources=' portal-1 opencode-next-prompt-0.3.0-fixed opencode-next-prompt-0.3.0-source '
semver='[0-9]+\.[0-9]+\.[0-9]+'
glue() {
  [[ $own_sources == *" $1 "* || $1 == nixos-rebuild-ng-* || $1 == nix-update-* || $1 == systemd-boot ||
    $1 =~ ^rex-${semver}$ || $1 =~ ^rex-linux-(amd64|arm64)\.tar\.gz$ ]]
}
uncached() {
  local plan shown name src drv
  local -a drvs
  plan=$("${nix[@]}" build --dry-run "$1" 2>&1 >/dev/null) || {
    echo "$plan" >&2
    return 1
  }
  mapfile -t drvs < <(sed -n '/will be built:/,/will be fetched/p' <<<"$plan" | grep -o '/nix/store/[^ ]*\.drv')
  [ "${#drvs[@]}" -gt 0 ] || return 0
  shown=$("${nix[@]}" derivation show "${drvs[@]}" | jq -r '
    (.derivations // .) | to_entries[] | .key as $drv | .value
    # Packages with structured attributes keep src outside env.
    | ((.structuredAttrs // ((.env.__json // "{}") | fromjson)).src // .env.src // "" | tostring) as $src
    | select($src != "" or (.outputs.out.hash // null) != null)
    | [.name, (if (.outputs.out.hash // null) != null then "" else $src end), $drv] | join("|")') || return 1
  while IFS='|' read -r name src drv; do
    [ -n "$name" ] || continue
    if [[ $src != *" "* && -f $src && ! $src =~ \.(tar(\.[a-z0-9]+)?|tgz|zip|gz|bz2|xz|zst)$ ]]; then continue; fi
    glue "$name" || missing+=("$name ($drv)")
  done <<<"$shown"
}
