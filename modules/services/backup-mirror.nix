# Second copy of vps's restic backups, pulled by the NUC from R2 every
# morning into /srv/restic/vps (the 3-2-1 rule: R2 + this disk, plus the
# btrfs snapshots on vps). Pulled, not pushed: vps holds no credential
# for this copy, so a compromised VPS cannot delete it. Longer history than
# R2 (local disk is free). Failures alert on Telegram, like vps's jobs.
#
# Credentials: vps's own, from modules/hosts/secrets.yaml (R2_*, RESTIC_*,
# TELEGRAM_*). Keep ~/.config/sops/age/keys.txt (on homeserver) and RESTIC_PASSWORD
# in the external password manager. homeserver itself is not backed up here.
#
# Restore from here: sudo -E restic -r /srv/restic/vps restore latest
#   --target /tmp/restore (password = RESTIC_PASSWORD).
{
  flake.modules.nixos.backup-mirror =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      secret = config.sops.placeholder;
      repo = "/srv/restic/vps";
      mirror = pkgs.writeShellApplication {
        name = "vps-backup-mirror";
        runtimeInputs = [
          pkgs.jq
          pkgs.restic
        ];
        text = ''
          if ! restic cat config >/dev/null 2>&1; then
            # Same chunker parameters as R2: copied blobs deduplicate.
            restic init --from-repo "$RESTIC_FROM_REPOSITORY" --copy-chunker-params
          fi
          restic copy
          restic forget --host vps --keep-daily 14 --keep-weekly 8 --keep-monthly 12 --prune
          restic check --read-data-subset=5%
          echo "mirror complete: $(restic snapshots --json --host vps | jq length) snapshots"
        '';
      };
    in
    {
      sops.templates."backup-mirror.env".content = ''
        RESTIC_FROM_REPOSITORY=${secret.RESTIC_REPOSITORY}
        RESTIC_FROM_PASSWORD=${secret.RESTIC_PASSWORD}
        RESTIC_PASSWORD=${secret.RESTIC_PASSWORD}
        AWS_ACCESS_KEY_ID=${secret.R2_ACCESS_KEY_ID}
        AWS_SECRET_ACCESS_KEY=${secret.R2_SECRET_ACCESS_KEY}
      '';
      environment.systemPackages = [ pkgs.restic ];
      systemd.tmpfiles.rules = [ "d /srv/restic 0700 root root -" ];

      systemd.services.vps-backup-mirror = {
        description = "Copy vps's restic backups from R2 to /srv/restic/vps";
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
        onFailure = [ "telegram-alert@%n.service" ];
        environment = {
          HOME = "/root";
          RESTIC_REPOSITORY = repo;
          XDG_CACHE_HOME = "/var/cache/restic";
        };
        serviceConfig = {
          Type = "oneshot";
          EnvironmentFile = config.sops.templates."backup-mirror.env".path;
          ExecStart = lib.getExe mirror;
          CacheDirectory = "restic";
          IOSchedulingClass = "idle";
          Nice = 10;
        };
      };
      systemd.timers.vps-backup-mirror = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          # After vps's 02:30 backup (+15 min jitter) and its 04:00 upgrade.
          OnCalendar = "*-*-* 06:30:00";
          Persistent = true;
        };
      };
    };
}
