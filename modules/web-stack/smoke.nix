# End-to-end check of the running stack: `sudo web-stack-smoke`, also run
# after every nixos-upgrade, then a Telegram summary of what the nightly
# deployment changed (scripts/web-stack/report.sh). Failures alert (telegram-alert@).
{
  flake.modules.nixos.web-stack =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # Top-level /opt directories a service declares: the smoke test flags any
      # other as a leftover.
      optDirs = lib.unique (
        lib.concatMap (m: if lib.isList m then m else [ ]) (
          builtins.split "/opt/([A-Za-z0-9._-]+)" (builtins.toJSON config.webStack.services)
        )
      );
      report = pkgs.writeShellApplication {
        name = "web-stack-report";
        runtimeInputs = [
          config.systemd.package
          config.nix.package
          pkgs.curl
          pkgs.jq
          pkgs.gawk
          pkgs.gnugrep
          pkgs.gnused
          pkgs.coreutils
          pkgs.hostname
        ];
        text = builtins.readFile ../../scripts/web-stack/report.sh;
      };
      smoke = pkgs.writeShellApplication {
        name = "web-stack-smoke";
        runtimeInputs = [
          pkgs.curl
          pkgs.gawk
          pkgs.gnugrep
          pkgs.coreutils
          # getent decides whether a public host exists: without it every
          # HTTPS check was silently skipped under systemd.
          pkgs.getent
          pkgs.jq
          config.systemd.package
        ];
        text =
          "export CADDYFILE=${config.webStack.caddyfile}\n"
          + "export OPT_DIRS=${lib.escapeShellArg (lib.concatStringsSep " " optDirs)}\n"
          + builtins.readFile ../../scripts/web-stack/smoke-test.sh;
      };
    in
    {
      environment.systemPackages = [ smoke ];
      systemd.services.nixos-upgrade.onSuccess = [ "web-stack-smoke.service" ];
      systemd.services.web-stack-smoke = {
        description = "Web stack end-to-end check";
        onFailure = [ "telegram-alert@%n.service" ];
        onSuccess = [ "web-stack-report.service" ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${smoke}/bin/web-stack-smoke";
          TimeoutStartSec = "20min";
        };
      };
      # Telegram summary of a nightly deployment, once the smoke test passed.
      systemd.services.web-stack-report = {
        description = "Telegram summary of the nightly deployment";
        onFailure = [ "telegram-alert@%n.service" ];
        serviceConfig = {
          Type = "oneshot";
          EnvironmentFile = config.sops.templates."telegram.env".path;
          ExecStart = lib.getExe report;
          StateDirectory = "web-stack-report";
          TimeoutStartSec = "10min";
        };
      };
    };
}
