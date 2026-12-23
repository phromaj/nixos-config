# Immich: photos and videos, on the NUC with the originals on a NAS. Reached at
# https://photos.example.com: vps's Caddy forwards to port 2283 over
# Tailscale, nothing is open on the router (modules/web-stack/caddy.nix).
#
# On the SSD (/var/lib/immich): database, thumbnails, transcoded videos. On the
# NAS disk: the originals, in Immich/admin/<year>/<month> (storage template),
# and the incoming files, in Immich/upload: filing one is then a rename instead
# of a copy. Immich checks for its marker file in library/ and refuses
# to start while the disk is away; systemd keeps retrying.
#
# Backup: restic (encrypted) to Google Drive through rclone, every night. The
# OAuth client only sees the files it created (scope drive.file). Thumbnails and
# transcodes are left out, Immich rebuilds them.
# Restore: sudo restic-immich restore latest --target /tmp/restore
#   (password = RESTIC_PASSWORD), then the newest dump of backups/ (Immich docs).
let
  port = 2283;
  library = "/var/lib/immich/library";
in
{
  flake.modules.nixos.immich =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.immich;
    in
    {
      services.immich = {
        enable = true;
        host = "0.0.0.0"; # firewall: Tailscale only, below
        inherit port;
        # Everything is set here: the web settings page becomes read-only.
        settings = {
          server.externalDomain = "https://photos.example.com";
          storageTemplate = {
            enabled = true;
            hashVerificationEnabled = true;
            template = "{{y}}/{{MM}}/{{filename}}";
          };
          # Sign in with Google (OAuth project "homeserver-backup"); an account must
          # already exist with the same address, nobody can register.
          oauth = {
            enabled = true;
            autoRegister = false;
            issuerUrl = "https://accounts.google.com";
            clientId = "example.apps.googleusercontent.com";
            clientSecret._secret = config.sops.secrets.IMMICH_OAUTH_CLIENT_SECRET.path;
            scope = "openid email profile";
            buttonText = "Google";
            mobileOverrideEnabled = true;
            mobileRedirectUri = "https://photos.example.com/api/oauth/mobile-redirect";
          };
          # Two old cores: one heavy job at a time.
          job = {
            thumbnailGeneration.concurrency = 2;
            metadataExtraction.concurrency = 4;
            videoConversion.concurrency = 1;
            smartSearch.concurrency = 1;
            faceDetection.concurrency = 1;
          };
          # iPhone, Safari and Chromium play HEVC: no H.264 copy of every video.
          ffmpeg.acceptedVideoCodecs = [
            "h264"
            "hevc"
          ];
          # Multilingual search.
          machineLearning.clip.modelName = "XLM-Roberta-Large-Vit-B-32";
        };
      };

      services.postgresql.package = pkgs.postgresql_18;

      # Only Immich can read the mount.
      fileSystems.${library} = {
        device = "//192.168.1.2/share/Immich";
        fsType = "cifs";
        options = [
          "credentials=${config.sops.secrets.NAS_CREDENTIALS.path}"
          "vers=3.1.1"
          "uid=${cfg.user}"
          "gid=${cfg.group}"
          "file_mode=0600"
          "dir_mode=0700"
          "nosuid"
          "nodev"
          "_netdev"
          "nofail"
          "x-systemd.automount"
          "x-systemd.mount-timeout=15s"
        ];
      };

      # Same mount as library/, or a rename would not be possible.
      systemd.tmpfiles.settings.immich-upload."${cfg.mediaLocation}/upload"."L".argument =
        "library/upload";

      systemd.services.immich-server = {
        unitConfig.StartLimitIntervalSec = 0;
        serviceConfig = {
          RestartSec = lib.mkForce 30;
          Nice = 5;
        };
      };
      systemd.services.immich-machine-learning.serviceConfig = {
        Nice = 15;
        MemoryMax = "5G";
      };

      sops.templates."rclone-gdrive.conf".content = lib.generators.toINI { } {
        gdrive = {
          type = "drive";
          scope = "drive.file";
          client_id = config.sops.placeholder.GDRIVE_CLIENT_ID;
          client_secret = config.sops.placeholder.GDRIVE_CLIENT_SECRET;
          token = config.sops.placeholder.GDRIVE_TOKEN;
        };
      };
      services.restic.backups.immich = {
        initialize = true;
        repository = "rclone:gdrive:immich-restic";
        rcloneConfigFile = config.sops.templates."rclone-gdrive.conf".path;
        passwordFile = config.sops.secrets.RESTIC_PASSWORD.path;
        paths = map (d: "${cfg.mediaLocation}/${d}") [
          "library" # upload/ is in it
          "profile"
          "backups" # Immich dumps its database there at 02:00
        ];
        # Drive is slow with many small files.
        extraBackupArgs = [ "--pack-size=64" ];
        pruneOpts = [
          "--keep-daily 7"
          "--keep-weekly 4"
          "--keep-monthly 12"
        ];
        runCheck = true;
        checkOpts = [ "--read-data-subset=2%" ];
        timerConfig = {
          OnCalendar = "03:00";
          Persistent = true;
        };
      };
      systemd.services.restic-backups-immich = {
        onFailure = [ "telegram-alert@%n.service" ];
        serviceConfig = {
          IOSchedulingClass = "idle";
          Nice = 10;
        };
      };

      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ port ];
    };
}
