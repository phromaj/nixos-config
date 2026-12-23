# NUC homeserver: common base + server-specific selection.
{
  flake.modules.homeManager.homeserver =
    { osConfig, ... }:
    let
      vps = {
        User = "alice";
        IdentityFile = "~/.ssh/id_ed25519";
        IdentitiesOnly = true;
        HostKeyAlias = "vps";
      };
    in
    {
      # Access to the VPS over the Internet or the tailnet, with the NUC's own key.
      programs.ssh = {
        enable = true;
        enableDefaultConfig = false;
        includes = [ "~/.ssh/config.local" ];
        settings = {
          "vps vps-public" = vps // {
            HostName = "203.0.113.10";
          };
          vps-tailscale = vps // {
            HostName = osConfig.deploy.peer.address;
          };
          "github.com" = {
            User = "git";
            IdentityFile = "~/.ssh/id_ed25519";
            IdentitiesOnly = true;
          };
        };
      };

      systemd.user.tmpfiles.rules = [ "d %h/dev - - - -" ];
    };
}
