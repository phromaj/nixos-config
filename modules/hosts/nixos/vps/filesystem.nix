# Disk device and stack/swap subvolumes (shared GPT/btrfs layout: hosts/nixos/configuration.nix).
{
  flake.modules.nixos.vps.disko.devices.disk.main = {
    device = "/dev/vda";
    content.partitions.root.content.subvolumes = {
      # Stack data (configs, databases): its own subvolume, easy to snapshot.
      # Caches are excluded from backups, not from here.
      "@opt" = {
        mountpoint = "/opt";
        mountOptions = [
          "compress=zstd"
          "noatime"
        ];
      };
      # Swap besides zram: Paperless OCR can spike.
      "@swap" = {
        mountpoint = "/.swapvol";
        swap.swapfile.size = "4G";
      };
    };
  };
}
