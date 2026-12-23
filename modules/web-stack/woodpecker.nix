# Woodpecker CI: native server and local-backend agents. Pipelines run directly
# on this host as the agent user, without isolation, so only trusted events may
# start one: never enable pull requests from forks on a public repository. The
# SSH keys they use are restricted (modules/services/ci/builder.nix).
{
  flake.modules.nixos.web-stack =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      ms = config.webStack.lib;
      agents = {
        ci = {
          labels = "type=ci";
          port = "3001";
        };
        deploy = {
          labels = "!type=deploy";
          port = "3002";
        };
      };
      agentUnits = map (name: "woodpecker-agent-${name}.service") (lib.attrNames agents);
    in
    {
      services.woodpecker-server = {
        enable = true;
        package = pkgs.unstable.woodpecker-server;
        environment = {
          WOODPECKER_GITHUB = "true";
          WOODPECKER_OPEN = "false";
          WOODPECKER_ADMIN = "alice";
          WOODPECKER_REPO_OWNERS = "alice";
          WOODPECKER_DATABASE_DRIVER = "sqlite3";
          WOODPECKER_DATABASE_DATASOURCE = "/var/lib/woodpecker-server/woodpecker.sqlite";
          WOODPECKER_DISABLE_USER_AGENT_REGISTRATION = "true";
          WOODPECKER_LOG_LEVEL = "info";
          WOODPECKER_SERVER_ADDR = "127.0.0.1:8001";
          WOODPECKER_GRPC_ADDR = "127.0.0.1:9000";
        };
        environmentFile = config.sops.templates."woodpecker-server.env".path;
      };

      services.woodpecker-agents.agents = lib.mapAttrs (name: spec: {
        enable = true;
        package = pkgs.unstable.woodpecker-agent;
        environment = {
          WOODPECKER_SERVER = "127.0.0.1:9000";
          WOODPECKER_BACKEND = "local";
          WOODPECKER_MAX_WORKFLOWS = "1";
          WOODPECKER_AGENT_LABELS = spec.labels;
          WOODPECKER_BACKEND_LOCAL_TEMP_DIR = "/var/lib/woodpecker-agent-${name}";
          # Keeps the agent's registration across restarts (default: /etc).
          WOODPECKER_AGENT_CONFIG_FILE = "/var/lib/woodpecker-agent-${name}/agent.conf";
          WOODPECKER_BACKEND_LOCAL_ISOLATED_HOME = "true";
          WOODPECKER_HEALTHCHECK_ADDR = "127.0.0.1:${spec.port}";
        };
        environmentFile = [ config.sops.templates."woodpecker-agent.env".path ];
        path = [
          pkgs.git
          pkgs.git-lfs
          pkgs.bash
          pkgs.coreutils
          pkgs.openssh
          pkgs.jq
          pkgs.woodpecker-plugin-git
          config.nix.package
        ];
      }) agents;

      systemd.services = {
        woodpecker-server.serviceConfig = ms.fixedUser "alice" "web" // {
          BindPaths = [ "/opt/woodpecker/server:/var/lib/woodpecker-server" ];
          ReadWritePaths = [ "/var/lib/woodpecker-server" ];
        };
      }
      // lib.mapAttrs' (
        name: _:
        lib.nameValuePair "woodpecker-agent-${name}" {
          after = [ "woodpecker-server.service" ];
          serviceConfig = {
            StateDirectory = "woodpecker-agent-${name}";
            # Go binaries used by trusted pipelines (uncover, native tsc) probe
            # CAP_NET_RAW with capset(); seccomp must return EPERM, not SIGSYS.
            SystemCallErrorNumber = "EPERM";
          };
        }
      ) agents;

      webStack.services = {
        woodpecker-server = {
          inherit (pkgs.unstable.woodpecker-server) version;
          url = "http://${config.services.woodpecker-server.environment.WOODPECKER_SERVER_ADDR}/version";
          stateDirs = [ "/opt/woodpecker" ];
        };
      }
      // lib.mapAttrs' (
        name: _:
        lib.nameValuePair "woodpecker-agent-${name}" {
          inherit (pkgs.unstable.woodpecker-agent) version;
        }
      ) agents;

      sops.templates = {
        "woodpecker-server.env" = ms.secretEnv [ "woodpecker-server.service" ] (
          lib.genAttrs [
            "WOODPECKER_HOST"
            "WOODPECKER_GITHUB_CLIENT"
            "WOODPECKER_GITHUB_SECRET"
            "WOODPECKER_GITHUB_WEBHOOK_SECRET"
            "WOODPECKER_AGENT_SECRET"
            "WOODPECKER_GRPC_SECRET"
          ] ms.secret
        );
        "woodpecker-agent.env" = ms.secretEnv agentUnits {
          WOODPECKER_AGENT_SECRET = ms.secret "WOODPECKER_AGENT_SECRET";
        };
      };
    };
}
