# Web stack runtime: shared helpers, the registry every service adds itself to
# (webStack.services) and the health checks built from it. Every service is a
# NixOS unit; its data stays under /opt.
{
  flake.modules.nixos.web-stack =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.webStack;
      envFile = vars: lib.concatStrings (lib.mapAttrsToList (k: v: "${k}=${v}\n") vars);
    in
    {
      options.webStack = {
        services = lib.mkOption {
          default = { };
          description = "Native units, health endpoints and persistent state.";
          type = lib.types.attrsOf (
            lib.types.submodule (
              { name, ... }:
              {
                options = {
                  unit = lib.mkOption {
                    type = lib.types.str;
                    default = "${name}.service";
                  };
                  url = lib.mkOption {
                    type = lib.types.str;
                    default = "";
                  };
                  version = lib.mkOption { type = lib.types.str; };
                  stateDirs = lib.mkOption {
                    type = lib.types.listOf lib.types.str;
                    default = [ ];
                  };
                };
              }
            )
          );
        };
        lib = lib.mkOption {
          readOnly = true;
          description = "Helpers for the service files.";
          type = lib.types.attrsOf lib.types.raw;
          default = {
            inherit envFile;
            # dotenv sops template wired to restart its consuming unit(s).
            secretEnv = restartUnits: vars: {
              content = envFile vars;
              inherit restartUnits;
            };
            # Any secret of vps's secrets.yaml or the shared one (modules/general/sops.nix).
            secret = n: config.sops.placeholder.${n};
            # Override a DynamicUser nixpkgs module to run under a fixed owner.
            fixedUser = user: group: {
              DynamicUser = lib.mkForce false;
              User = lib.mkForce user;
              Group = lib.mkForce group;
              StateDirectory = lib.mkForce [ ];
            };
            # Extract "host:port" from an internal http:// URL in webStack.services.
            urlHost = url: builtins.head (lib.splitString "/" (lib.removePrefix "http://" url));
          };
        };
      };

      config = {
        # The name Beszel's database stores for its agent.
        networking.hosts."127.0.0.1" = [ "beszel-agent" ];
        environment.etc."web-stack/native.json".text = builtins.toJSON cfg.services;

        systemd.services =
          (lib.mapAttrs' (
            _: service:
            lib.nameValuePair (lib.removeSuffix ".service" service.unit) {
              partOf = [ "web-stack.target" ];
            }
          ) cfg.services)
          // {
            web-stack-health = {
              description = "Check and recover native web services";
              onFailure = [ "telegram-alert@%n.service" ];
              path = [
                config.systemd.package
                pkgs.coreutils
              ];
              serviceConfig = {
                Type = "oneshot";
                RuntimeDirectory = "web-stack-health";
                RuntimeDirectoryPreserve = true;
                TimeoutStartSec = "2min";
                ExecStart = "${lib.getExe pkgs.python3} -IS ${../../scripts/web-stack/health.py}";
              };
            };
          };

        systemd.timers.web-stack-health = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnBootSec = "5min";
            OnUnitInactiveSec = "1min";
          };
        };

        systemd.targets.web-stack = {
          description = "Web stack";
          wantedBy = [ "multi-user.target" ];
        };
        systemd.tmpfiles.rules = [
          # Root-owned, or tmpfiles refuses to create the apps' directories
          # below it ("unsafe path transition").
          "d /opt 0755 root root -"
        ];
      };
    };
}
