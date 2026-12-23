# `telegram-alert@<unit>.service`: a Telegram message with the last lines of
# a failed unit, wired with onFailure by the jobs that must never fail
# silently. The bot is a shared secret (modules/hosts/secrets.yaml).
{
  flake.modules.nixos.server =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      alert = pkgs.writeShellApplication {
        name = "telegram-alert";
        runtimeInputs = with pkgs; [
          coreutils
          curl
          hostname
          systemd
        ];
        text = ''
          unit=''${1:?usage: telegram-alert <failed-unit>}
          tail=$(journalctl -u "$unit" -n 12 --no-pager -o cat | cut -c1-200 || true)
          # The URL holds the token: pass it on stdin, out of `ps`.
          printf 'url = "https://api.telegram.org/bot%s/sendMessage"\n' "''${TELEGRAM_BOT_TOKEN:?}" |
            curl -fsS -m 20 -o /dev/null -K - \
              --data-urlencode "chat_id=''${TELEGRAM_CHAT_ID:?}" \
              --data-urlencode "text=❌ $(hostname): $unit failed
          $tail"
          echo "alert sent for $unit"
        '';
      };
    in
    {
      # Also sourced by web-stack-report.
      sops.templates."telegram.env".content = ''
        TELEGRAM_BOT_TOKEN=${config.sops.placeholder.TELEGRAM_BOT_TOKEN}
        TELEGRAM_CHAT_ID=${config.sops.placeholder.TELEGRAM_CHAT_ID}
      '';
      systemd.services."telegram-alert@" = {
        description = "Telegram alert: %i failed";
        serviceConfig = {
          Type = "oneshot";
          EnvironmentFile = config.sops.templates."telegram.env".path;
          ExecStart = "${lib.getExe alert} %i";
        };
      };
    };
}
