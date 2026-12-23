# What a machine declares about itself (`host = { … }` in its default.nix):
# its name and the versions it was installed with. Home Manager reads them
# through osConfig.host (never specialArgs).
{ lib, ... }:
let
  options.host = {
    name = lib.mkOption {
      type = lib.types.str;
      description = "Host name.";
    };
    state = {
      version = lib.mkOption {
        type = lib.types.str;
        description = "NixOS and Home Manager state version at install time. NEVER change it.";
      };
      darwin = lib.mkOption {
        type = lib.types.nullOr lib.types.int;
        default = null;
        description = "nix-darwin state version at install time. NEVER change it.";
      };
    };
  };
  common =
    { config, ... }:
    {
      inherit options;
      config.networking.hostName = config.host.name;
    };
in
{
  flake.modules.nixos.base = common;
  flake.modules.darwin.base = common;
}
