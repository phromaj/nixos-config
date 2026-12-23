# The alice account. Login shell: modules/programs/fish.nix. Machine-specific
# keys: the machine's configuration.nix.
{
  # Fully declared here (no manual change persists).
  flake.modules.nixos.base = {
    users.mutableUsers = false;

    users.users.alice = {
      isNormalUser = true;
      description = "Alice";
      extraGroups = [ "wheel" ];
      openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAx4U5n0vG+nzj6yx5VFCRL/wRk3xy/CFFVxXnfyUFoB alice@laptop"
      ];
    };

    # No password (SSH key login only) → passwordless sudo
    # for the wheel group. Root has no password: it is locked.
    security.sudo.wheelNeedsPassword = false;
  };

  # Rex on the phone reaches both servers.
  flake.modules.nixos.server.users.users.alice.openssh.authorizedKeys.keys = [
    "ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBESYVYUvDj5LBOQyvvrg1EQmYb+A4uUMeA0fLns/YuIP+OpaGWGedMFaVh57UgqcvoN789c8zw2OlQrx/aHWMIk= rex@phone"
  ];

  # Existing macOS account. knownUsers is required for nix-darwin to change the
  # shell; for an existing account it only changes the group and the shell.
  flake.modules.darwin.base = {
    system.primaryUser = "alice";
    users.knownUsers = [ "alice" ];
    users.users.alice = {
      uid = 501;
      home = "/Users/alice";
    };
  };
}
