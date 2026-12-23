# homeserver's network: no Ethernet port, a Thunderbolt→Ethernet adapter (never
# disable Thunderbolt). SSH from the LAN as well as Tailscale.
{ lib, ... }:
{
  flake.modules.nixos.homeserver =
    { config, ... }:
    {
      systemd.network.networks."10-wired" = {
        # "en*" rather than an exact name: if the Thunderbolt adapter is replaced
        # (or a USB dongle added), the machine stays reachable.
        matchConfig.Name = "en*";
        networkConfig = {
          DHCP = "yes";
          IPv6AcceptRA = true;
        };
        # DHCP identifier = MAC address → the router hands out the same IP (192.168.1.10)
        dhcpV4Config = {
          ClientIdentifier = "mac";
          # Keep homeserver's own DNS independent of its local AdGuard Home so
          # rebuilds, CI and alerts keep working even if AdGuard restarts.
          UseDNS = false;
        };
        linkConfig = {
          RequiredForOnline = "routable";
          # IPv6 comes up first, but the NAS share is mounted over IPv4.
          RequiredFamilyForOnline = "ipv4";
        };
      };

      services.resolved.settings.Resolve.DNS = [
        "9.9.9.9"
        "149.112.112.112"
        "8.8.8.8"
      ];

      # LAN: SSH allowed (router IPv4 + link-local IPv6)
      networking.firewall.extraInputRules = ''
        ip saddr 192.168.1.0/24 tcp dport 22 accept
        ip6 saddr fe80::/10 tcp dport 22 accept
        ip saddr 192.168.1.0/24 udp dport 60000-61000 accept
        ip6 saddr fe80::/10 udp dport 60000-61000 accept
      '';

      assertions = [
        (config.accessGuard (
          (config.systemd.network.networks."10-wired".matchConfig.Name or null) == "en*"
        ) "homeserver's wired network must match \"en*\" (Thunderbolt adapter)")
        (config.accessGuard (
          !(lib.elem "thunderbolt" config.boot.blacklistedKernelModules)
          && !(lib.elem "tg3" config.boot.blacklistedKernelModules)
        ) "homeserver's Thunderbolt/tg3 Ethernet kernel modules must not be blacklisted")
        (config.accessGuard (lib.hasInfix "tcp dport 22 accept" config.networking.firewall.extraInputRules) "homeserver must keep LAN SSH firewall rules")
      ];
    };
}
