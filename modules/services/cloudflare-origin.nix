# Cloudflare-only origin: every *.example.com host is proxied by Cloudflare
# (WAF, DDoS protection, rate limiting), so public HTTP(S) to vps must come
# from Cloudflare's edge; a direct request to the IP would bypass the WAF.
#
# Filtered at prerouting because Caddy is reached through the public addresses:
# the filter sees the traffic before the input chain, so allowedTCPPorts alone
# would not restrict it. The chain covers IPv4 and IPv6.
#
# Only packets to the public addresses (10-wan) are filtered: SSH (22),
# Tailscale, loopback and private networks are untouched. Ranges from https://www.cloudflare.com/ips/ (checked 2026-11-11).
{
  flake.modules.nixos.cloudflare-origin =
    { config, lib, ... }:
    let
      public = map (a: lib.head (lib.splitString "/" a)) config.systemd.network.networks."10-wan".address;
      v4 = lib.filter (a: !lib.hasInfix ":" a) public;
      v6 = lib.filter (lib.hasInfix ":") public;
      set = lib.concatStringsSep ", ";
      cloudflare4 = [
        "173.245.48.0/20"
        "103.21.244.0/22"
        "103.22.200.0/22"
        "103.31.4.0/22"
        "141.101.64.0/18"
        "108.162.192.0/18"
        "190.93.240.0/20"
        "188.114.96.0/20"
        "197.234.240.0/22"
        "198.41.128.0/17"
        "162.158.0.0/15"
        "104.16.0.0/13"
        "104.24.0.0/14"
        "172.64.0.0/13"
        "131.0.72.0/22"
      ];
      cloudflare6 = [
        "2400:cb00::/32"
        "2606:4700::/32"
        "2803:f800::/32"
        "2405:b500::/32"
        "2405:8100::/32"
        "2a06:98c0::/29"
        "2c0f:f248::/32"
      ];
    in
    {
      networking.nftables.tables.cloudflare-origin = {
        family = "inet";
        content = ''
          set cloudflare4 {
            type ipv4_addr; flags interval
            elements = { ${set cloudflare4} }
          }
          set cloudflare6 {
            type ipv6_addr; flags interval
            elements = { ${set cloudflare6} }
          }
          chain prerouting {
            type filter hook prerouting priority mangle; policy accept;
            # The host and its containers reaching the public IP (hairpin).
            iifname "lo" accept
            ip saddr { 10.0.0.0/8, 100.64.0.0/10, 172.16.0.0/12, 192.168.0.0/16 } accept
            ip daddr { ${set v4} } meta l4proto { tcp, udp } th dport { 80, 443 } ip saddr != @cloudflare4 counter drop
            ip6 daddr { ${set v6} } meta l4proto { tcp, udp } th dport { 80, 443 } ip6 saddr != @cloudflare6 counter drop
          }
        '';
      };
    };
}
