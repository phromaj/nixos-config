# The Mac: MacBook "macbook" (Apple Silicon), nix-darwin + Home Manager.
# This file lists what it uses; every other file in this folder adds to
# `flake.modules.darwin.macbook` (or homeManager.macbook: home.nix).
{ inputs, config, ... }:
let
  inherit (config.flake.modules) darwin homeManager;
  host = {
    name = "macbook";
    # Versions at install time. NEVER change them.
    state = {
      version = "26.05";
      darwin = 6;
    };
  };
in
{
  flake.darwinConfigurations.macbook = inputs.nix-darwin.lib.darwinSystem {
    modules = with darwin; [
      base
      macbook

      hammerspoon
      rex
      skills
    ];
  };

  flake.modules.darwin.macbook = {
    inherit host;
    nixpkgs.hostPlatform = "aarch64-darwin";
    home-manager.users.alice.imports = with homeManager; [
      base
      common
      macbook

      opencode-browse
      vscode
      hammerspoon
      rustdesk
    ];
  };
}
