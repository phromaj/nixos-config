# Automatic updates of the servers from the GitHub repo (validated branch).
{
  flake.modules.nixos.server =
    { config, lib, ... }:
    {
      # The repo is private: root reads it with the machine's SSH host key,
      # registered as a read-only deploy key on GitHub.
      # Root only: alice keeps a separate key (~/.ssh/id_ed25519) for GitHub.
      programs.ssh.extraConfig = ''
        Match host github.com localuser root
          User git
          IdentityFile /etc/ssh/ssh_host_ed25519_key
          IdentitiesOnly yes
      '';

      # Fails, hence alerts, when the peer server did not confirm the
      # deployment (modules/services/deploy.nix): the timer then rolls back.
      # No automatic reboot without remote boot validation.
      systemd.services.nixos-upgrade = {
        description = "Apply the validated configuration with rollback";
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
        onFailure = [ "telegram-alert@%n.service" ];
        serviceConfig = {
          Type = "oneshot";
          # A stuck download must not block every later run.
          TimeoutStartSec = "2h";
          ExecStart = "/run/current-system/sw/bin/nixos-deploy --auto";
        };
      };
      systemd.timers.nixos-upgrade = lib.mkIf config.deploy.automatic {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "04:00";
          RandomizedDelaySec = "30min";
          Persistent = true;
        };
      };
    };
}
