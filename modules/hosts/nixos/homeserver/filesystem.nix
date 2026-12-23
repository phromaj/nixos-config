# SSD device and service-data subvolume (shared GPT/btrfs layout: hosts/nixos/configuration.nix).
{
  flake.modules.nixos.homeserver.disko.devices.disk.main = {
    device = "/dev/disk/by-id/ata-EXAMPLE_SSD_0000";
    # service data: a dedicated subvolume, easy to snapshot
    content.partitions.root.content.subvolumes."@srv" = {
      mountpoint = "/srv";
      mountOptions = [
        "compress=zstd"
        "noatime"
      ];
    };
  };
}
