#!/usr/bin/env bash
# Exercise real paths in an isolated tree, including a previously unknown host.
set -euo pipefail
root=$PWD
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp sgconfig.yml "$tmp/"
mkdir -p "$tmp/lint/rules"
cp lint/rules/*.yml "$tmp/lint/rules/"
cp lint/host-own-slots.yml.in "$tmp/lint/"
cd "$tmp"
file=modules/hosts/nixos/new-host/sub/module.nix
mac=modules/hosts/darwin/macbook/default.nix
mkdir -p "${file%/*}" "${mac%/*}" modules/hosts/nixos/vps
lint=(bash "$root/scripts/ci/lint.sh" architecture)

echo '{ flake.modules.darwin.macbook = { x = { nixos.base = 1; }; }; flake.darwinConfigurations.macbook = { }; }' > "$mac"
echo '{ flake.modules.nixos.new-host = { }; flake.modules.homeManager.new-host.home.stateVersion = "26.05"; flake.nixosConfigurations.new-host = { }; }' > "$file"
"${lint[@]}"

for slot in flake.modules.nixos.vps flake.modules.homeManager.macbook \
  flake.nixosConfigurations.new-host-extra flake.modules.nixos.base.foo \
  flake.modules.homeManager.dev perSystem flake.overlays.x; do
  echo "{ $slot = { }; }" > "$file"
  if output=$("${lint[@]}" "$file" 2>&1) || [[ $output != *'error[host-own-slots-nixos-new-host]'* ]]; then
    echo "Expected host-own-slots to reject $slot: $output" >&2
    exit 1
  fi
done
# A targeted scan ignores unrelated files, a full scan must catch the violation.
"${lint[@]}" "$mac"
if output=$("${lint[@]}" 2>&1) || [[ $output != *'error[host-own-slots-nixos-new-host]'* ]]; then
  echo "Full scan missed $file: $output" >&2
  exit 1
fi
