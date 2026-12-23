# Store cleanup: determinate-nixd collects garbage by free disk space (the
# only collector); nh only expires what pins the store, nightly: all but the
# 3 newest generations and the current one, and stale result/.direnv gcroots.
# Home Manager has no generations of its own (it lives in the system's).
let
  cleanArgs = "--keep 3 --keep-since 0h --no-gc";
in
{
  flake.modules.nixos.base =
    { config, lib, ... }:
    {
      programs.nh = {
        enable = true;
        clean = {
          enable = true;
          dates = "03:00";
          extraArgs = cleanArgs;
        };
      };

      # Deduplicate each path as it enters the store.
      nix.settings.auto-optimise-store = true;

      assertions = [
        {
          assertion = !config.nix.gc.automatic;
          message = "determinate-nixd is the sole garbage collector; keep nix.gc.automatic = false.";
        }
        {
          assertion = lib.hasInfix "--no-gc" config.programs.nh.clean.extraArgs;
          message = "nh clean must only expire generations/gcroots (--no-gc); determinate-nixd owns GC.";
        }
      ];
    };

  flake.modules.darwin.base =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # Determinate Nix's own profile (nix-darwin no longer provides nix)
      path = "/nix/var/nix/profiles/default/bin:/usr/bin:/bin:/usr/sbin:/sbin";
    in
    {
      # Determinate Nix includes the macOS fix for on-ingest deduplication.
      determinateNix.customSettings.auto-optimise-store = true;

      # nix-darwin has no nh module (Home Manager's runs as the user and cannot
      # clean the system profile): a root daemon at 3:00, or on wake if the Mac
      # was asleep (launchd catches up).
      launchd.daemons.nh-clean = {
        command = "${lib.getExe pkgs.nh} clean all ${cleanArgs}";
        serviceConfig = {
          EnvironmentVariables.PATH = path;
          StartCalendarInterval = [
            {
              Hour = 3;
              Minute = 0;
            }
          ];
          StandardOutPath = "/var/log/nh-clean.log";
          StandardErrorPath = "/var/log/nh-clean.log";
          ProcessType = "Background";
        };
      };

      assertions = [
        {
          assertion = lib.hasInfix "--no-gc" config.launchd.daemons.nh-clean.command;
          message = "nh-clean must only expire generations/gcroots (--no-gc); determinate-nixd owns GC.";
        }
      ];
    };
}
