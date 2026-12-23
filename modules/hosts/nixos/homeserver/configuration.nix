# homeserver's deployment (modules/services/deploy.nix).
{
  flake.modules.nixos.homeserver =
    { config, ... }:
    {
      programs.ssh.knownHosts.vps.publicKey = config.deploy.peer.hostKey;

      deploy.peer = {
        address = "100.64.0.2"; # vps
        hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHWK1wx/zKcMpTA+xesDMtOwo1qxJYKUjxozBXhGlJfL";
        key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHQtR7BLQpG1ZCnvD0Kdb6g098Re3PaAL64q/YhESLxX vps-confirm";
      };
    };
}
