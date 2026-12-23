# Root-usable admin tools on every NixOS machine (the user's own terminal
# tools: modules/programs/shell.nix).
{
  flake.modules.nixos.base =
    { pkgs, ... }:
    {
      environment.systemPackages = with pkgs; [
        git
        curl
        rsync
        pciutils
        usbutils
        lm_sensors
        smartmontools
        btrfs-progs
        htop
      ];
    };
}
