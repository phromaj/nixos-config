# Home Manager inside NixOS and nix-darwin. Each host lists its Home Manager
# modules in `home-manager.users.alice.imports` (its default.nix); `base`
# is the part every machine gets.
{ inputs, ... }:
let
  common =
    { pkgs, ... }:
    {
      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        # A file in the way of a managed one (an app replaced its link) is
        # moved aside with a timestamp: an older backup never blocks activation.
        backupCommand = pkgs.writeShellScript "home-manager-backup" ''
          ${pkgs.coreutils}/bin/mv "$1" "$1.pre-nix-$(${pkgs.coreutils}/bin/date +%Y%m%d-%H%M%S)"
        '';
      };
    };
in
{
  flake.modules.nixos.base.imports = [
    inputs.home-manager.nixosModules.home-manager
    common
  ];
  flake.modules.darwin.base.imports = [
    inputs.home-manager.darwinModules.home-manager
    common
  ];

  flake.modules.homeManager.base = {
    # home-manager man page: built locally, useless (docs are online)
    manual.manpages.enable = false;
    # No "N unread news items" banner after every switch
    news.display = "silent";
  };
}
