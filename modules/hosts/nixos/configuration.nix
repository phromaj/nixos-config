# Every NixOS machine: network stack, locale, journald, swap, docs, temp files.
# Servers (homeserver, vps) also share systemd-boot and the GPT/btrfs disko layout.
{ inputs, ... }:
{
  flake.modules.nixos.base =
    { pkgs, ... }:
    {
      networking = {
        useNetworkd = true;
        useDHCP = false;
        nftables.enable = true;
      };

      time.timeZone = "Europe/Paris";
      i18n.defaultLocale = "en_US.UTF-8";
      i18n.extraLocaleSettings.LC_TIME = "fr_FR.UTF-8";
      # All locales, as Hydra builds them: the default subset (C, en_US, fr_FR)
      # is in no binary cache, so every stdenv update would need a local build.
      i18n.glibcLocales = pkgs.glibcLocales;
      console.keyMap = "fr";

      # Compressed swap in RAM rather than on the SSD
      zramSwap.enable = true;

      services.journald.settings.Journal.SystemMaxUse = "500M";

      # Man pages only.
      documentation.man.enable = true;
      documentation.doc.enable = false;
      documentation.info.enable = false;

      # /tmp emptied at every boot; ~/.cache purged of files unused
      # for 30 days (systemd-tmpfiles-clean, daily). Agent sessions and
      # credentials (~/.claude, ~/.codex...) are left alone.
      boot.tmp.cleanOnBoot = true;
      systemd.tmpfiles.rules = [ "e /home/alice/.cache - - - 30d" ];
    };

  flake.modules.nixos.server = {
    imports = [ inputs.disko.nixosModules.disko ];

    boot.loader = {
      systemd-boot = {
        enable = true;
        configurationLimit = 10;
        editor = false;
      };
      timeout = 3;
    };

    # Shared GPT/ESP/btrfs layout; each server adds its disk device and extra subvolumes.
    disko.devices.disk.main = {
      type = "disk";
      content = {
        type = "gpt";
        partitions = {
          ESP = {
            size = "1G";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [ "umask=0077" ];
            };
          };
          root = {
            size = "100%";
            content = {
              type = "btrfs";
              extraArgs = [ "-f" ];
              subvolumes =
                let
                  opts = [
                    "compress=zstd"
                    "noatime"
                  ];
                in
                {
                  "@root" = {
                    mountpoint = "/";
                    mountOptions = opts;
                  };
                  "@nix" = {
                    mountpoint = "/nix";
                    mountOptions = opts;
                  };
                  "@home" = {
                    mountpoint = "/home";
                    mountOptions = opts;
                  };
                  "@log" = {
                    mountpoint = "/var/log";
                    mountOptions = opts;
                  };
                  "@snapshots" = {
                    mountpoint = "/.snapshots";
                    mountOptions = opts;
                  };
                };
            };
          };
        };
      };
    };
  };
}
