# Network-wide DNS resolver and ad/tracker blocker (AdGuard Home).
# Runs natively on port 53 (LAN + Tailscale only) with Quad9 + Google
# DoH in parallel, EDNS Client Subnet for optimal CDN/YouTube steering, and
# optimistic caching for sub-millisecond local responses.
let
  quad9 = [
    "9.9.9.9"
    "149.112.112.112"
  ];
in
{
  flake.modules.nixos.adguardhome = {
    # Free port 53 from systemd-resolved's local stub listener.
    services.resolved.settings.Resolve.DNSStubListener = false;

    services.adguardhome = {
      enable = true;
      mutableSettings = false;
      openFirewall = false;

      settings = {
        http.address = "0.0.0.0:3000";
        dns = {
          bind_hosts = [ "0.0.0.0" ];
          port = 53;
          upstream_dns = quad9 ++ [ "https://dns.google/dns-query" ];
          upstream_mode = "parallel";
          bootstrap_dns = quad9 ++ [ "8.8.8.8" ];
          fallback_dns = [
            "8.8.8.8"
            "1.1.1.1"
          ];
          enable_dnssec = false;
          edns_client_subnet = {
            enabled = true;
            use_custom = false;
          };
          cache_size = 16777216;
          cache_ttl_min = 60;
          cache_ttl_max = 86400;
          cache_optimistic = true;
          ratelimit = 0;
          blocking_mode = "default";
          use_private_ptr_resolvers = true;
          local_ptr_upstreams = [ "192.168.1.1" ];
          private_networks = [
            "192.168.0.0/16"
            "100.64.0.0/10"
            "fe80::/10"
            "fc00::/7"
          ];
        };

        filtering = {
          protection_enabled = true;
          filtering_enabled = true;
          filters_update_interval = 24;
          safe_search.enabled = false;
          safebrowsing_enabled = false;
          parental_enabled = false;
        };

        filters = [
          {
            enabled = true;
            id = 1;
            name = "AdGuard DNS filter";
            url = "https://adguardteam.github.io/HostlistsRegistry/assets/filter_1.txt";
          }
          {
            enabled = true;
            id = 2;
            name = "HaGeZi Multi NORMAL";
            url = "https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/adblock/multi.txt";
          }
          {
            enabled = true;
            id = 3;
            name = "HaGeZi Threat Intelligence Feeds (Mini)";
            url = "https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/adblock/tif.mini.txt";
          }
        ];

        querylog = {
          enabled = true;
          interval = "168h";
          size_memory = 1000;
        };

        statistics = {
          enabled = true;
          interval = "720h";
        };
      };
    };

    systemd.services.adguardhome.onFailure = [ "telegram-alert@%n.service" ];

    # DNS (53) and web UI (3000) restricted to LAN and Tailscale — never public.
    networking.firewall.extraInputRules = ''
      ip saddr { 192.168.1.0/24, 100.64.0.0/10 } udp dport 53 accept
      ip saddr { 192.168.1.0/24, 100.64.0.0/10 } tcp dport { 53, 3000 } accept
      ip6 saddr fe80::/10 udp dport 53 accept
      ip6 saddr fe80::/10 tcp dport { 53, 3000 } accept
    '';
  };
}
