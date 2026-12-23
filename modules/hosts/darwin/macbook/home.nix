# Mac macbook: macOS-only tools, PATH order and SSH hosts. Agents: modules/programs/.
{
  flake.modules.homeManager.macbook =
    { pkgs, lib, ... }:
    let
      homeserver = {
        User = "alice";
        IdentityFile = "~/.ssh/id_ed25519";
      };
    in
    {
      programs.codex.settings.mcp_servers.cloudflare.url = "https://mcp.cloudflare.com/mcp";
      programs.codex.settings.mcp_servers.browse = {
        command = lib.getExe pkgs.agents.opencode-browse;
        args = [ "mcp" ];
      };

      rex.hosts = [
        {
          id = "00000000-0000-4000-8000-000000000001";
          label = "homeserver";
          icon = "server.rack";
          endpoints = [
            "https://homeserver.example-tailnet.ts.net"
            "ssh://homeserver"
            "ssh://homeserver-relay"
          ];
        }
        {
          id = "00000000-0000-4000-8000-000000000002";
          label = "vps";
          icon = "cloud";
          endpoints = [
            "https://vps.example-tailnet.ts.net"
            "ssh://vps"
          ];
        }
      ];

      # macOS only: tools macOS lacks or ships too old.
      home.packages = with pkgs; [
        bashInteractive # macOS ships bash 3.2
        mas # interactive Mac App Store CLI; brew bundle gets its own Nix dependency
        mpv
        rsync # macOS ships openrsync
      ];

      # Nix tools first, then helper commands shipped by Homebrew apps.
      programs.fish.shellInit = lib.mkAfter ''
        fish_add_path --move --append --path /opt/homebrew/bin /opt/homebrew/sbin
        fish_add_path --move --prepend --path /etc/profiles/per-user/$USER/bin /run/current-system/sw/bin /nix/var/nix/profiles/default/bin
      '';

      programs.ssh = {
        enable = true;
        enableDefaultConfig = false;
        # Local additions first; optional integrations (absent files are ignored).
        includes = [
          "~/.ssh/config.local"
          "~/.orbstack/ssh/config"
          "~/.colima/ssh_config"
        ];
        settings = {
          "*".IdentitiesOnly = true;
          vps = {
            HostName = "203.0.113.10";
            User = "alice";
          };
          homeserver = homeserver // {
            HostName = "192.168.1.10";
          };
          homeserver-tailscale = homeserver // {
            HostName = "100.64.0.1";
            HostKeyAlias = "192.168.1.10";
          };
          homeserver-relay = homeserver // {
            HostName = "100.64.0.1";
            ProxyJump = "vps";
            HostKeyAlias = "192.168.1.10";
          };
        };
      };
    };
}
