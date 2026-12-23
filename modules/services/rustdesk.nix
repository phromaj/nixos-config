# RustDesk: the server on vps (nixos.rustdesk) and the client settings
# (homeManager.rustdesk), reached at rd.example.com (DNS-only record:
# Cloudflare does not proxy these ports).
#
# The private key is RUSTDESK_KEY in the machine's secrets.yaml (base64 seed
# + public key, as hbbs writes id_ed25519): a reinstall keeps it, so clients
# never change. Both daemons read it from KEY, out of `ps`, and refuse clients
# signed with another key: nobody else can connect through the server or use
# the relay (OSS hbbs still lets anyone register an ID).
#
# Only 21115-21117/tcp and 21116/udp are public. The WebSocket ports
# (21118/21119, web client) stay closed: hbbs and hbbr trust X-Real-IP there.
# Sessions are end-to-end encrypted and mostly peer-to-peer; the relay only
# carries the rest, without the default per-session bandwidth caps.
let
  host = "rd.example.com";
  publicKey = "ZXhhbXBsZS1ydXN0ZGVzay1wdWJsaWMta2V5LTAwMDA=";
in
{
  flake.modules.nixos.rustdesk =
    { config, lib, ... }:
    let
      tcp = [
        21115
        21116
        21117
      ];
      ports = lib.concatMapStringsSep ", " toString tcp;
      env = config.sops.templates."rustdesk.env".path;
      hardening = {
        EnvironmentFile = env;
        Restart = "always";
        RestartSec = 5;
        UMask = "0077";
        CapabilityBoundingSet = "";
        AmbientCapabilities = "";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        PrivateTmp = true;
        ProcSubset = "pid";
        DevicePolicy = "closed";
        MemoryDenyWriteExecute = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX"
          "AF_NETLINK"
        ];
        SystemCallArchitectures = "native";
        SystemCallFilter = [
          "@system-service"
          "~@privileged"
        ];
      };
    in
    {
      services.rustdesk-server = {
        enable = true;
        # Opens the WebSocket ports too: the firewall below opens the others.
        openFirewall = false;
        signal.relayHosts = [ host ];
      };

      sops.templates."rustdesk.env" = {
        content = ''
          KEY=${config.sops.placeholder.RUSTDESK_KEY}
        '';
        restartUnits = [
          "rustdesk-signal.service"
          "rustdesk-relay.service"
        ];
      };

      systemd.services.rustdesk-signal = {
        onFailure = [ "telegram-alert@%n.service" ];
        serviceConfig = hardening;
      };
      systemd.services.rustdesk-relay = {
        onFailure = [ "telegram-alert@%n.service" ];
        # Defaults cap a session at 128 Mb/s, cut to 32 Mb/s after 30 min of
        # heavy use, and the relay at 1 Gb/s: lifted (Mb/s) so the link is
        # the only limit. Only key holders reach the relay.
        environment = {
          SINGLE_BANDWIDTH = "10000";
          LIMIT_SPEED = "10000";
          TOTAL_BANDWIDTH = "10000";
        };
        serviceConfig = hardening;
      };

      networking.firewall = {
        allowedTCPPorts = tcp;
        allowedUDPPorts = [ 21116 ];
      };

      # Per-address flood limits on new connections and on the UDP signalling
      # port. A real client opens a handful of connections per session and
      # sends a heartbeat every few seconds; established streams (the relay's
      # video) are never matched, so this costs no throughput.
      networking.nftables.tables.rustdesk-limits = {
        family = "inet";
        content = ''
          set tcp4 { type ipv4_addr; flags dynamic, timeout; timeout 2m; size 65536; }
          set tcp6 { type ipv6_addr; flags dynamic, timeout; timeout 2m; size 65536; }
          set udp4 { type ipv4_addr; flags dynamic, timeout; timeout 2m; size 65536; }
          set udp6 { type ipv6_addr; flags dynamic, timeout; timeout 2m; size 65536; }
          chain input {
            type filter hook input priority filter - 10; policy accept;
            tcp dport { ${ports} } ct state new add @tcp4 { ip saddr limit rate over 60/minute burst 60 packets } counter drop
            tcp dport { ${ports} } ct state new add @tcp6 { ip6 saddr limit rate over 60/minute burst 60 packets } counter drop
            udp dport 21116 add @udp4 { ip saddr limit rate over 20/second burst 100 packets } counter drop
            udp dport 21116 add @udp6 { ip6 saddr limit rate over 20/second burst 100 packets } counter drop
          }
        '';
      };
    };

  # The client keeps its settings and its own state (ID, keys, peers) in one
  # rewritable TOML file, so the server and key are merged into its [options]
  # at each activation instead of a read-only file. The app reads the file at
  # start: restart RustDesk after a change.
  flake.modules.homeManager.rustdesk =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      dir =
        if pkgs.stdenv.hostPlatform.isDarwin then
          "Library/Preferences/com.carriez.RustDesk"
        else
          ".config/rustdesk";
      python = pkgs.python3.withPackages (p: [ p.tomlkit ]);
      merge = pkgs.writeText "rustdesk-options.py" ''
        import pathlib, sys, tomlkit
        path = pathlib.Path(sys.argv[1])
        want = {"custom-rendezvous-server": sys.argv[2], "key": sys.argv[3]}
        doc = tomlkit.parse(path.read_text()) if path.exists() else tomlkit.document()
        options = doc.setdefault("options", tomlkit.table())
        if all(options.get(k) == v for k, v in want.items()):
            sys.exit(0)
        options.update(want)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(tomlkit.dumps(doc))
        print(f"RustDesk: server set in {path}, restart RustDesk to apply")
      '';
    in
    {
      home.activation.rustdeskServer = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run ${lib.getExe python} ${merge} \
          '${config.home.homeDirectory}/${dir}/RustDesk2.toml' '${host}' '${publicKey}'
      '';
    };
}
