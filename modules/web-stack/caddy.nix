# Caddy: TLS for every *.example.com host (80/443), behind Cloudflare
# (modules/services/cloudflare-origin.nix). Routes are generated from the
# native service registry (webStack.services) so ports stay in one place.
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
      upstream = svc: ms.urlHost config.webStack.services.${svc}.url;
      block = host: body: ''
        ${host}.example.com {
        ${body}
        }
      '';
      ssoRoutes = {
        monitor = "beszel";
        docs = "paperless";
      };
      # Public hosts handle their own auth (or are oauth2-proxy itself).
      publicRoutes = {
        auth = "oauth2-proxy";
        woodpecker = "woodpecker-server";
      };
      caddyfile = pkgs.writeText "Caddyfile" ''
        # Caddy terminates TLS (ACME); upstreams listen on loopback. Protected
        # hosts go through Google SSO (forward_auth to oauth2-proxy, cookie on
        # .example.com).
        {
        	admin off
        	email alice@example.com
        	# Close lingering connections before systemd's 5 s stop timeout kills Caddy.
        	grace_period 3s
        	# Port 80 only redirects to HTTPS: HTTP/1 (no "HTTP/2 skipped" warnings).
        	servers :80 {
        		protocols h1
        	}
        }

        (oauth2) {
        	forward_auth http://${upstream "oauth2-proxy"} {
        		uri /oauth2/auth
        		copy_headers X-Auth-Request-User X-Auth-Request-Email X-Auth-Request-Preferred-Username Authorization
        		@bad status 401
        		handle_response @bad {
        			redir https://auth.example.com/oauth2/start?rd=https://{host}{uri} temporary
        		}
        	}
        }

        (portal) {
        	handle {
        		import oauth2
        		reverse_proxy ${upstream "portal"}
        	}
        }

        http://example.com {
        	redir https://example.com{uri} 308
        }

        example.com {
        	redir https://www.example.com{uri} permanent
        }

        www.example.com {
        	import portal
        }

        homepage.example.com {
        	import portal
        }

        ${lib.concatStringsSep "\n" (
          lib.mapAttrsToList (
            sub: svc:
            block sub ''
              	import oauth2
              	reverse_proxy ${upstream svc}''
          ) ssoRoutes
          ++ lib.mapAttrsToList (sub: svc: block sub "	reverse_proxy ${upstream svc}") publicRoutes
        )}
        # Immich runs on homeserver, reached over Tailscale; it has its own accounts.
        # /privacy: the page Google asks of the OAuth app behind its sign-in.
        photos.example.com {
        	respond /privacy "Personal photo server. Google sign-in only identifies its owner; no data is shared."
        	reverse_proxy ${config.deploy.peer.address}:2283
        }
        linkding.example.com {
        	@api path /api/*
        	handle @api {
        		reverse_proxy ${upstream "linkding"}
        	}
        	handle {
        		import oauth2
        		reverse_proxy ${upstream "linkding"}
        	}
        }
      '';
    in
    {
      options.webStack.caddyfile = lib.mkOption {
        type = lib.types.path;
        readOnly = true;
        default = caddyfile;
        description = "Caddy's configuration.";
      };

      config = {
        services.caddy = {
          enable = true;
          package = pkgs.unstable.caddy;
          configFile = config.webStack.caddyfile;
          # The Caddyfile intentionally disables the admin API.
          enableReload = false;
          dataDir = "/opt/caddy/native";
        };
        systemd.services.caddy.environment = {
          XDG_DATA_HOME = "/opt/caddy/native/data";
          XDG_CONFIG_HOME = "/opt/caddy/native/config";
        };
        systemd.tmpfiles.rules = [
          "d /opt/caddy 0755 root root -"
        ]
        ++ map (d: "d ${d} 0750 caddy caddy -") [
          "/opt/caddy/native"
          "/opt/caddy/native/data"
          "/opt/caddy/native/config"
        ];
        webStack.services.caddy = {
          inherit (pkgs.unstable.caddy) version;
          stateDirs = [ "/opt/caddy" ];
        };

        networking.firewall.allowedTCPPorts = [
          80
          443
        ];
      };
    };
}
