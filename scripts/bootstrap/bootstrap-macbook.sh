#!/bin/bash
# First nix-darwin run on the Mac (once). Run it in a real
# terminal (asks for the sudo password):
#   bash ~/Developer/nix-config/scripts/bootstrap/bootstrap-macbook.sh
# Idempotent: safe to run again.
set -euo pipefail
FLAKE="$HOME/Developer/nix-config"

# 1. Determinate Nix (Determinate.pkg, the installer Determinate recommends for
# nix-darwin). It also migrates an upstream Nix install in place, keeping the store.
if [ ! -x /usr/local/bin/determinate-nixd ]; then
  # A nix.conf left by nix-darwin (symlink) would stop the installer from writing
  # Determinate's own.
  if [ -L /etc/nix/nix.conf ]; then sudo rm /etc/nix/nix.conf; fi
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  pkg="$tmp/Determinate.pkg"
  curl -sSfL -o "$pkg" https://install.determinate.systems/determinate-pkg/stable/Universal
  /usr/sbin/pkgutil --check-signature "$pkg" | grep -q 'Developer ID Installer: Determinate Systems, Inc. (X3JQ4VPJZ6)'
  sudo /usr/sbin/installer -pkg "$pkg" -target /
fi
# shellcheck disable=SC1091
. /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh

# 2. /etc files nix-darwin will manage: moved aside (name documented by nix-darwin).
# /etc/nix/nix.conf stays: it belongs to determinate-nixd.
for f in /etc/bashrc /etc/zshrc /etc/zprofile /etc/zshenv /etc/nix/nix.custom.conf; do
  if [ -f "$f" ] && [ ! -L "$f" ]; then
    dest="$f.before-nix-darwin"
    [ ! -e "$dest" ] || dest="$dest.$(date +%s)" # keep an earlier backup
    sudo mv "$f" "$dest"
  fi
done

# 3. The admin age key edits the secrets.yaml files (sops): restore it
# from the password manager (or `scp homeserver:.config/sops/age/keys.txt`).
if [ ! -f "$HOME/.config/sops/age/keys.txt" ]; then
  echo "restore the admin age key to ~/.config/sops/age/keys.txt (password manager)" >&2
fi

# 4. First nix-darwin run (afterwards: `sudo darwin-rebuild switch --flake ...`)
# Caches passed explicitly: nix.custom.conf does not list them yet.
CACHES=(--option extra-substituters "https://nix-community.cachix.org https://cache.numtide.com"
  --option extra-trusted-public-keys "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs= niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g=")
sudo -H /nix/var/nix/profiles/default/bin/nix "${CACHES[@]}" --accept-flake-config \
  run "github:nix-darwin/nix-darwin/nix-darwin-26.11#darwin-rebuild" -- \
  switch --flake "$FLAKE#macbook" "${CACHES[@]}"

echo
echo "OK. Open a NEW Rex tab (Nix fish shell)."
echo "Auto-update key to add on GitHub (Claude can do it):"
cat /etc/nix-config/deploy_ed25519.pub
