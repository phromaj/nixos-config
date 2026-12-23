# Hardware specific to an older Intel NUC (Ivy Bridge).
#
# Constraints to know:
#  - No Ethernet port: networking goes through a Thunderbolt→Ethernet adapter
#    (Broadcom BCM57762, tg3 driver). Never disable Thunderbolt.
#  - The BIOS locks its settings: they cannot be changed
#    from the OS. So we fix what we can from Linux (fan, power-on).
{
  flake.modules.nixos.homeserver =
    {
      lib,
      pkgs,
      modulesPath,
      ...
    }:
    {
      imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];

      nixpkgs.hostPlatform = "x86_64-linux";

      boot.initrd.availableKernelModules = [
        "ahci"
        "xhci_pci"
        "ehci_pci"
        "usbhid"
        "usb_storage"
        "sd_mod"
      ];
      boot.kernelModules = [
        "kvm-intel"
        "nct6775" # Nuvoton NCT6776 fan controller
      ];

      hardware.cpu.intel.updateMicrocode = true;
      boot.loader.efi.canTouchEfiVariables = true;

      # --- Fan -------------------------------------------------------------------
      # The BIOS forces 39 % (≈3000 rpm) while the CPU is below 79 °C.
      # Quiet curve on fan2/pwm2 (CPU PECI sensor). Tested: the fan stalls
      # below ~11 %; floor set to 19 % (≈1300 rpm). 100 % load → 54 °C max.
      systemd.services.nuc-fan-curve = {
        description = "Quiet fan curve (NCT6776)";
        wantedBy = [ "multi-user.target" ];
        after = [ "systemd-modules-load.service" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = ''
          H=""
          for h in /sys/class/hwmon/hwmon*; do
            [ "$(cat "$h/name")" = nct6776 ] && H="$h"
          done
          [ -n "$H" ] || { echo "nct6776 not found" >&2; exit 1; }
          w() { echo "$2" > "$H/$1"; }
          # top to bottom so the curve stays monotonic while being written
          w pwm2_auto_point5_temp 87000; w pwm2_auto_point5_pwm 255
          w pwm2_auto_point4_temp 80000; w pwm2_auto_point4_pwm 200
          w pwm2_auto_point3_temp 70000; w pwm2_auto_point3_pwm 130
          w pwm2_auto_point2_temp 60000; w pwm2_auto_point2_pwm 80
          w pwm2_auto_point1_temp 50000; w pwm2_auto_point1_pwm 50
          echo "curve applied to $H"
        '';
      };

      # --- Power on after a power outage ------------------------------------------
      # Same as "After Power Failure = Power On": bit AFTERG3_EN of register
      # GEN_PMCON_3 (PCH, 00:1f.0, 0xA4) set to 0. The BIOS sets it back to 1 on every boot.
      systemd.services.power-on-after-power-loss = {
        description = "Power on automatically after a power outage";
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = "${lib.getExe' pkgs.pciutils "setpci"} -s 00:1f.0 0xa4.b=0x00:0x01";
        };
      };
    };
}
