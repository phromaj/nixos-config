# State versions come from each machine's `host.state` (its default.nix):
# they set data formats, not the system version, and never change.
{
  flake.modules.nixos.base =
    { config, ... }:
    {
      system.stateVersion = config.host.state.version;
      home-manager.users.alice.home.stateVersion = config.host.state.version;
    };

  flake.modules.darwin.base =
    { config, ... }:
    {
      system.stateVersion = config.host.state.darwin;
      home-manager.users.alice.home.stateVersion = config.host.state.version;
    };
}
