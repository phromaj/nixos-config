# Remote access guard: the servers have no screen (vps: panel VNC only), so
# a change that would lock us out fails evaluation instead of deploying.
# Checks the evaluated configuration, so an override elsewhere is caught too.
# Each server adds its own guards next to its network (its network.nix).
{ lib, ... }:
{
  flake.modules.nixos.server =
    { config, ... }:
    let
      ssh = config.services.openssh;
      tailscale = config.networking.firewall.interfaces.tailscale0 or { };
      guard = assertion: message: {
        inherit assertion;
        message = "access guard: ${message}.";
      };
    in
    {
      options.accessGuard = lib.mkOption {
        readOnly = true;
        default = guard;
        description = "Builds an access-guard assertion: guard <assertion> <message>.";
      };
      config.assertions = [
        (guard ssh.enable "sshd must stay enabled")
        (guard (lib.elem "alice" (ssh.settings.AllowUsers or [ ])) "sshd must allow alice")
        (guard (config.users.users.alice.openssh.authorizedKeys.keys != [ ]) "alice must keep SSH keys")
        (guard (lib.elem 22 (tailscale.allowedTCPPorts or [ ])) "SSH must stay open on tailscale0")
        (guard config.services.tailscale.enable "Tailscale must stay enabled (remote access, deployment)")
      ];
    };
}
