# Monthly btrfs scrub on the servers: detects silent corruption.
{
  flake.modules.nixos.server.services.btrfs.autoScrub = {
    enable = true;
    interval = "monthly";
  };
}
