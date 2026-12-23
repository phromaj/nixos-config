# homeserver's deployment and CI (modules/services/deploy.nix, ci/).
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

      ci = {
        # Woodpecker CI builds x86_64-linux and runs the tests here (.woodpecker/ci.yaml).
        targets = [
          "homeserver"
          "checks"
        ];
        # Woodpecker steps on vps leave through its Tailscale address.
        from = [ "100.64.0.2" ];
      };
    };
}
