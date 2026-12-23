# Backups: restic to Cloudflare R2, daily at 02:30 (scripts/web-stack/backup.sh);
# every Sunday a tenth of the data is read back. homeserver pulls a second copy
# (modules/services/backup-mirror.nix).
{
  flake.modules.nixos.web-stack =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      ms = config.webStack.lib;
      resticEnv = config.sops.templates."restic.env".path;
      backup = pkgs.writeShellApplication {
        name = "web-stack-backup";
        runtimeInputs = with pkgs; [
          coreutils
          gnugrep
          gnused
          gawk
          restic
          sqlite
          curl
          util-linux
        ];
        text = ''
          : "''${RESTIC_ENV_FILE:=${resticEnv}}"
          export PG_BIN=${pkgs.postgresql_18}/bin
        ''
        + builtins.readFile ../../scripts/web-stack/backup.sh;
      };
      service = description: execStart: extra: {
        inherit description;
        onFailure = [ "telegram-alert@%n.service" ];
        environment = {
          HOME = "/root";
          XDG_CACHE_HOME = "/var/cache/restic";
        };
        serviceConfig = {
          Type = "oneshot";
          EnvironmentFile = resticEnv;
          ExecStart = execStart;
          CacheDirectory = "restic";
          MemoryMax = "1G";
          IOSchedulingClass = "idle";
          Nice = 10;
        }
        // extra;
      };
    in
    {
      sops.templates."restic.env".content = ms.envFile {
        RESTIC_REPOSITORY = ms.secret "RESTIC_REPOSITORY";
        RESTIC_PASSWORD = ms.secret "RESTIC_PASSWORD";
        AWS_ACCESS_KEY_ID = ms.secret "R2_ACCESS_KEY_ID";
        AWS_SECRET_ACCESS_KEY = ms.secret "R2_SECRET_ACCESS_KEY";
      };

      environment.systemPackages = [
        backup
        pkgs.restic
      ];

      systemd.services.web-stack-backup = service "Web stack restic backup" (lib.getExe backup) {
        PrivateTmp = true;
        TasksMax = 256;
      };
      # `restic check` alone only checks the repo's structure: read back a
      # different tenth of the packs each week (R2 egress is free).
      systemd.services.web-stack-backup-verify =
        service "Web stack restic backup: read back 10% of the data"
          "${lib.getExe pkgs.restic} check --read-data-subset=10%"
          { };

      systemd.timers = {
        web-stack-backup = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "*-*-* 02:30:00";
            Persistent = true;
            RandomizedDelaySec = 900;
          };
        };
        web-stack-backup-verify = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "Sun *-*-* 05:30:00";
            Persistent = true;
          };
        };
      };
    };
}
