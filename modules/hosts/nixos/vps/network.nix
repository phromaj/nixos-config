# The provider hands out static addresses (no DHCP): the ones the provider
# assigned to this VPS, matched by MAC so the interface name does not matter.
# Public SSH: CI steps and homeserver-relay reach it there.
{ lib, ... }:
{
  flake.modules.nixos.vps =
    { config, ... }:
    {
      systemd.network.networks."10-wan" = {
        matchConfig.MACAddress = "02:00:00:00:00:01";
        address = [
          "203.0.113.10/24"
          "2001:db8::10/64"
        ];
        routes = [
          {
            Gateway = "203.0.113.1";
            GatewayOnLink = true;
          }
          {
            Gateway = "fe80::1";
            GatewayOnLink = true;
          }
        ];
        networkConfig.IPv6AcceptRA = false;
        linkConfig.RequiredForOnline = "routable";
      };
      networking.nameservers = [
        "1.1.1.1"
        "9.9.9.9"
        "2606:4700:4700::1111"
      ];

      # BBR + fq: higher throughput and lower queueing delay on lossy paths
      # for everything served from here (RustDesk relay, web apps).
      boot.kernelModules = [ "tcp_bbr" ];
      boot.kernel.sysctl = {
        "net.core.default_qdisc" = "fq";
        "net.ipv4.tcp_congestion_control" = "bbr";
      };

      networking.firewall.allowedTCPPorts = [ 22 ];
      # Tailscale SSH answers on the tailnet address (its ACLs, not
      # authorized_keys). No exit node: this VPS does not forward traffic.
      services.tailscale.extraSetFlags = [
        "--ssh"
        "--advertise-exit-node=false"
      ];
      # Only the keys declared in this repo: a restored home may hold
      # an old ~/.ssh/authorized_keys whose entries would win over them.
      services.openssh.authorizedKeysInHomedir = false;

      assertions = [
        (config.accessGuard (lib.elem 22 config.networking.firewall.allowedTCPPorts) "vps must keep public SSH")
      ];
    };
}
