# Agent skills (~/.agents/skills via skills.sh, linked into ~/.claude/skills),
# refreshed every Monday (launchd on the Mac, a systemd user timer elsewhere).
{
  flake.overlays.skills-refresh = final: _prev: {
    skills-refresh = final.writeShellApplication {
      name = "skills-refresh";
      runtimeInputs = with final; [
        nodejs
        jq
        git
        gnused
        coreutils
      ];
      text = builtins.readFile ../../scripts/agents/skills-refresh.sh;
    };
  };

  flake.modules.darwin.skills =
    { lib, pkgs, ... }:
    {
      # User agent in nix-darwin (home-manager forces /bin/sh in Login Items).
      launchd.user.agents.skills-refresh = {
        command = lib.getExe pkgs.skills-refresh;
        serviceConfig = {
          StartCalendarInterval = [
            {
              Weekday = 1;
              Hour = 11;
              Minute = 0;
            }
          ];
          StandardOutPath = "/tmp/skills-refresh.log";
          StandardErrorPath = "/tmp/skills-refresh.log";
        };
      };
    };

  flake.modules.homeManager.skills =
    { pkgs, lib, ... }:
    {
      home.packages = [ pkgs.skills-refresh ];
      systemd.user = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
        services.skills-refresh = {
          Unit.Description = "Refresh agent skills (skills.sh)";
          Service = {
            Type = "oneshot";
            ExecStart = lib.getExe pkgs.skills-refresh;
          };
        };
        timers.skills-refresh = {
          Unit.Description = "Refresh agent skills every Monday";
          Timer = {
            OnCalendar = "Mon 11:00";
            Persistent = true;
            RandomizedDelaySec = "30min";
          };
          Install.WantedBy = [ "timers.target" ];
        };
      };
    };
}
