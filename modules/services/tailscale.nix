# Remote access away from home, and the servers' deployment links.
{
  flake.modules.nixos.server.services.tailscale = {
    enable = true;
    openFirewall = true; # UDP 41641 for direct connections
  };
}
