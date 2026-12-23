# Bookmarks: linkding, logged in through the SSO headers.
{
  flake.modules.nixos.web-stack =
    { pkgs, ... }:
    {
      users.users.linkding.uid = 33;
      users.groups.linkding.gid = 33;
      services.linkding = {
        enable = true;
        package = pkgs.unstable.linkding;
        dataDir = "/opt/linkding/data";
        settings = {
          LD_ENABLE_AUTH_PROXY = "True";
          LD_AUTH_PROXY_USERNAME_HEADER = "HTTP_X_AUTH_REQUEST_EMAIL";
          LD_AUTH_PROXY_LOGOUT_URL = "https://auth.example.com/oauth2/sign_out";
          LD_CSRF_TRUSTED_ORIGINS = "https://linkding.example.com";
          # uWSGI logs only 4xx/5xx, not every health probe.
          LD_DISABLE_REQUEST_LOGS = "true";
        };
      };
      # uWSGI (die-on-term) exits 30 on a clean stop.
      systemd.services.linkding.serviceConfig.SuccessExitStatus = [ 30 ];
      webStack.services.linkding = {
        inherit (pkgs.unstable.linkding) version;
        url = "http://127.0.0.1:9090/";
        stateDirs = [ "/opt/linkding" ];
      };
    };
}
