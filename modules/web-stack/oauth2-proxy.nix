# Google SSO in front of the browser-facing apps (Caddy forward_auth).
{
  flake.modules.nixos.web-stack =
    { config, pkgs, ... }:
    let
      ms = config.webStack.lib;
    in
    {
      services.oauth2-proxy = {
        enable = true;
        package = pkgs.unstable.oauth2-proxy;
        keyFile = config.sops.templates."oauth2-proxy.env".path;
        httpAddress = "127.0.0.1:4180";
        upstream = [ "static://202" ];
        reverseProxy = true;
        trustedProxyIP = [
          "127.0.0.1"
          "::1"
        ];
        # Only these accounts: an email domain of "*" would accept any Google account.
        email.addresses = ''
          alice@example.com
          alice.admin@example.com
        '';
        redirectURL = "https://auth.example.com/oauth2/callback";
        cookie.domain = ".example.com";
        setXauthrequest = true;
        extraConfig = {
          whitelist-domain = ".example.com";
          cookie-samesite = "lax";
          pass-user-headers = true;
          skip-provider-button = true;
        };
      };
      webStack.services.oauth2-proxy = {
        inherit (pkgs.unstable.oauth2-proxy) version;
        url = "http://127.0.0.1:4180/ping";
      };
      sops.templates."oauth2-proxy.env" = ms.secretEnv [ "oauth2-proxy.service" ] {
        OAUTH2_PROXY_CLIENT_ID = ms.secret "OAUTH2_PROXY_CLIENT_ID";
        OAUTH2_PROXY_CLIENT_SECRET = ms.secret "OAUTH2_PROXY_CLIENT_SECRET";
        OAUTH2_PROXY_COOKIE_SECRET = ms.secret "OAUTH2_PROXY_COOKIE_SECRET";
      };
    };
}
