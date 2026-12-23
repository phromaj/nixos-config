{
  flake.modules.homeManager.bat =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      programs.bat = {
        enable = true;
        # Follow macOS appearance without waiting for terminal color-query replies.
        config.theme = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin "auto:system";
      };

      # Home Manager 26.11 rebuilds bat's cache on every activation, even
      # without custom themes or syntaxes: useless output, and a cache that
      # outlives bat upgrades. Keep it only when there is something to cache.
      home.activation.batCache = lib.mkIf (
        config.programs.bat.themes == { } && config.programs.bat.syntaxes == { }
      ) (lib.mkForce (lib.hm.dag.entryAnywhere ""));
    };
}
