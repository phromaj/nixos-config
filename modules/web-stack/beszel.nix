# Beszel: monitoring hub and its agent, both native, under fixed
# system users so /opt keeps its data.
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
      beszel = pkgs.unstable.beszel;
    in
    {
      services.beszel = {
        hub = {
          enable = true;
          package = beszel;
          dataDir = "/opt/beszel";
          environment = {
            APP_URL = "https://monitor.example.com";
            HEARTBEAT_INTERVAL = "60";
            TRUSTED_AUTH_HEADER = "X-Auth-Request-Email";
            TRUSTED_PROXY_IPS = "127.0.0.1,::1";
            DISABLE_PASSWORD_AUTH = "true";
          };
          environmentFile = config.sops.templates."beszel.env".path;
        };
        agent = {
          enable = true;
          package = beszel;
          environmentFile = config.sops.templates."beszel-agent.env".path;
        };
      };

      users.users.beszel-hub = {
        isSystemUser = true;
        group = "beszel-hub";
        uid = 989;
      };
      users.groups.beszel-hub.gid = 989;
      users.users.beszel-agent.uid = 988;
      users.groups.beszel-agent.gid = 988;

      systemd.services.beszel-hub.serviceConfig = ms.fixedUser "beszel-hub" "beszel-hub" // {
        RuntimeDirectory = lib.mkForce [ ];
        # The native module sets WorkingDirectory, but PocketBase defaults to
        # ./beszel_data. The existing database and SSH identity live here.
        ExecStartPre = lib.mkForce [
          "${beszel}/bin/beszel-hub migrate up --dir=${config.services.beszel.hub.dataDir}"
          "${beszel}/bin/beszel-hub migrate history-sync --dir=${config.services.beszel.hub.dataDir}"
        ];
        ExecStart = lib.mkForce "${beszel}/bin/beszel-hub serve --http=${config.services.beszel.hub.host}:${toString config.services.beszel.hub.port} --dir=${config.services.beszel.hub.dataDir}";
      };
      systemd.services.beszel-agent.serviceConfig = {
        DynamicUser = lib.mkForce false;
        User = lib.mkForce "beszel-agent";
        Group = lib.mkForce "beszel-agent";
      };
      # The agent tracks systemd units instead of container stats.
      systemd.tmpfiles.rules = [ "d /opt/beszel 0750 beszel-hub beszel-hub -" ];

      webStack.services = {
        beszel = {
          unit = "beszel-hub.service";
          inherit (beszel) version;
          url = "http://${config.services.beszel.hub.host}:${toString config.services.beszel.hub.port}/api/health";
          stateDirs = [ "/opt/beszel" ];
        };
        beszel-agent = {
          inherit (beszel) version;
        };
      };

      sops.templates = {
        "beszel.env" = ms.secretEnv [ "beszel-hub.service" ] {
          HEARTBEAT_URL = ms.secret "BESZEL_HEARTBEAT_URL";
        };
        "beszel-agent.env" = ms.secretEnv [ "beszel-agent.service" ] {
          KEY = ms.secret "BESZEL_AGENT_KEY";
          TOKEN = ms.secret "BESZEL_AGENT_TOKEN";
        };
      };
    };
}
