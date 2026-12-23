# The machine: an ARM VPS (aarch64), the public entry point. This file lists
# what it uses; every other file in this folder adds to `flake.modules.nixos.vps`.
# Reinstall on a new VPS: update network.nix (IPs, MAC) & filesystem.nix (disk),
# put /etc/ssh/ssh_host_* and /var/lib/tailscale* in extra/, run from homeserver:
#   nix run github:nix-community/nixos-anywhere -- --flake .#vps --build-on remote --extra-files extra/ root@<ip>
# then restore /opt & /home/alice and run `ssh vps sudo web-stack-smoke`.
{ inputs, config, ... }:
let
  inherit (config.flake.modules) nixos homeManager;
  host = {
    name = "vps";
    # Version at install time. NEVER change it: it sets the services' data
    # formats, not the system version.
    state.version = "26.05";
  };
in
{
  flake.nixosConfigurations.vps = inputs.nixpkgs.lib.nixosSystem {
    modules = with nixos; [
      base
      server
      vps

      web-stack
      cloudflare-origin
      rustdesk
      rex
    ];
  };

  flake.modules.nixos.vps = {
    inherit host;
    home-manager.users.alice.imports = with homeManager; [
      base
      common
      vps
    ];
  };
}
