# Hardware of the VPS: a KVM guest (virtio), UEFI only.
# There is no console besides the web VNC of the provider's panel ("Screen"):
# losing network access must stay reversible (nixos-deploy rollback).
{
  flake.modules.nixos.vps =
    { modulesPath, ... }:
    {
      imports = [ (modulesPath + "/profiles/qemu-guest.nix") ];
      nixpkgs.hostPlatform = "aarch64-linux";

      boot.initrd.availableKernelModules = [ "usbhid" ];
      # The panel's VNC is the only rescue screen.
      boot.kernelParams = [ "console=tty0" ];

      # The firmware's NVRAM cannot be trusted to keep entries: systemd-boot
      # also installs the fallback EFI/BOOT/BOOTAA64.EFI, which is what boots.
      boot.loader.efi.canTouchEfiVariables = false;

      services.qemuGuest.enable = true;
    };
}
