# SSH: keys only, never root. The servers accept Tailscale; each machine opens
# its own other paths (its network.nix: homeserver the LAN, vps the Internet).
let
  knownHosts."github.com".publicKey =
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";
in
{
  flake.modules.nixos.base = {
    programs.ssh.knownHosts = knownHosts;

    services.openssh = {
      enable = true;
      openFirewall = false; # opened selectively below
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
        AllowUsers = [ "alice" ];
      };
    };

    # mosh: sessions that survive network drops / client sleep.
    # Initial connection over SSH, then UDP 60000-61000.
    programs.mosh = {
      enable = true;
      openFirewall = false;
    };
  };

  flake.modules.darwin.base.programs.ssh.knownHosts = knownHosts;

  flake.modules.nixos.server = {
    networking.firewall = {
      # Tailscale: SSH allowed
      interfaces."tailscale0".allowedTCPPorts = [ 22 ];
      interfaces."tailscale0".allowedUDPPortRanges = [
        {
          from = 60000;
          to = 61000;
        }
      ];
    };
  };
}
