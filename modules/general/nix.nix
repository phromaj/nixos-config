# Nix on every machine: Determinate Nix (Determinate Systems' distribution:
# lazy trees, parallel evaluation, flakes and the nix command stable), driven
# by determinate-nixd, which also collects the store's garbage (modules/services/gc.nix).
# NixOS: the Determinate module installs it and writes `nix.settings` to
# /etc/nix/nix.custom.conf. macOS: Determinate.pkg installs it (see
# scripts/bootstrap/bootstrap-macbook.sh) and determinateNix.customSettings replaces nix-darwin's
# nix.* options; nix-darwin no longer manages Nix. /etc/nix/nix.conf belongs
# to determinate-nixd on both.
{ inputs, ... }:
let
  # Binary caches: official (default) + Determinate's (Nix itself, already in
  # determinate-nixd's nix.conf) + nix-community + numtide (AI agents).
  settings = {
    # Agents and the lock updater evaluate uncommitted trees on purpose.
    warn-dirty = false;
    extra-substituters = [
      "https://nix-community.cachix.org"
      "https://cache.numtide.com"
    ];
    extra-trusted-public-keys = [
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
    ];
  };
in
{
  flake.modules.nixos.base = {
    imports = [ inputs.determinate.nixosModules.default ];
    nix.settings = settings // {
      trusted-users = [ "@wheel" ];
    };
    # `nix shell nixpkgs#...` uses the system's nixpkgs (stable, same binaries)
    # rather than the module's default, Determinate's weekly nixpkgs-unstable.
    nix.registry.nixpkgs.flake = inputs.nixpkgs;
  };

  # Known determinate-nixd noise, each line of its backtrace logged apart:
  # the hourly FlakeHub refresh failure (the servers use public flakes
  # without a login) and daemon result lines it cannot parse yet. Other
  # daemon errors stay visible.
  flake.modules.nixos.base.systemd.services.nix-daemon.serviceConfig.LogFilterPatterns = [
    "~determinate_nixd::auth"
    "~src/auth/"
    "~determinate_nixd::api::logger"
    "~src/api/logger.rs"
  ];

  flake.modules.darwin.base =
    { config, ... }:
    {
      imports = [ inputs.determinate.darwinModules.default ];
      determinateNix = {
        enable = true;
        customSettings = settings // {
          trusted-users = [
            "root"
            "@admin"
          ];
        };
        # `nix shell nixpkgs#...` uses the system's nixpkgs (same binaries), as on NixOS.
        registry.nixpkgs.flake = inputs.nixpkgs-darwin;
      };
      assertions = [
        {
          assertion = config.determinateNix.enable && !config.nix.enable;
          message = "macbook uses Determinate Nix (`determinateNix.customSettings`); keep `nix.enable = false`.";
        }
      ];
    };
}
