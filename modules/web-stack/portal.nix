# The portal (github.com/phromaj/portal): start page of every service, with
# live status derived from webStack.services.
{ inputs, ... }:
{
  flake.modules.nixos.web-stack =
    { config, pkgs, ... }:
    let
      portal = inputs.portal.packages.${pkgs.stdenv.hostPlatform.system}.default;
      svcs = config.webStack.services;
      site = sub: "https://${sub}.example.com";
      # id and logo: icons/<logo>.svg in the portal repo; check: internal health URL.
      item =
        id: name: desc:
        {
          href ? site id,
          svc ? id,
          check ? svcs.${svc}.url,
        }:
        {
          inherit
            id
            name
            desc
            href
            check
            ;
          logo = id;
        };
      links = [
        {
          title = "Infra & Ops";
          links = [
            (item "beszel" "Beszel" "System monitoring" { href = site "monitor"; })
            (item "woodpecker" "Woodpecker CI" "CI/CD pipelines" { svc = "woodpecker-server"; })
            (item "paperless" "Docs" "Paperless-ngx" { href = site "docs"; })
          ];
        }
      ];
    in
    {
      environment.etc."web-stack/portal.json".text = builtins.toJSON links;
      systemd.services.portal = {
        description = "Web stack portal";
        wantedBy = [ "multi-user.target" ];
        environment = {
          HOST = "127.0.0.1";
          PORT = "3000";
          PORTAL_CONFIG = "/etc/web-stack/portal.json";
        };
        serviceConfig = {
          ExecStart = "${portal}/bin/portal";
          DynamicUser = true;
          Restart = "on-failure";
          NoNewPrivileges = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          PrivateTmp = true;
        };
      };
      webStack.services.portal = {
        inherit (portal) version;
        url = "http://127.0.0.1:3000/healthz";
      };
    };
}
