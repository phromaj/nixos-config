# The machine: an Intel NUC at home, "homeserver".
# This file lists what it uses; every other file in this folder adds to
# `flake.modules.nixos.homeserver` (hardware, disks, network, deployment, home).
{ inputs, config, ... }:
let
  inherit (config.flake.modules) nixos homeManager;
  host = {
    name = "homeserver";
    # Version at install time. NEVER change it: it sets the services' data
    # formats, not the system version.
    state.version = "26.05";
  };
in
{
  flake.nixosConfigurations.homeserver = inputs.nixpkgs.lib.nixosSystem {
    modules = with nixos; [
      base
      server
      homeserver

      backup-mirror
      ci-publish
      rex
      adguardhome
      immich
    ];
  };

  flake.modules.nixos.homeserver = {
    inherit host;
    home-manager.users.alice.imports = with homeManager; [
      base
      common
      homeserver
    ];
  };
}
