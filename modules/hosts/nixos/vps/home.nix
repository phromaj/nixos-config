# The VPS: common base + what runs there.
{
  flake.modules.homeManager.vps =
    {
      pkgs,
      lib,
      config,
      ...
    }:
    let
      home = config.home.homeDirectory;
      path = "${config.home.profileDirectory}/bin:/run/current-system/sw/bin";
    in
    {
      programs.opencode.settings.plugins = [ "opencode-mobile-notifications" ];

      systemd.user.services = {
        # OpenCode background server: what the OpenCode app reaches through
        # OpenTunnel (`opencode pair --remote`; route and password in
        # ~/.config/opencode/service.json). The CLI only spawns it on demand,
        # so without this unit the app loses the VPS after every reboot.
        opencode-service = {
          Unit.Description = "OpenCode background server (OpenTunnel remote access)";
          Service = {
            Environment = "PATH=${path}";
            WorkingDirectory = home;
            ExecStart = "${lib.getExe pkgs.agents.opencode2} serve --service";
            Restart = "always";
            RestartSec = 5;
            # Exits 128+15 on SIGTERM: a clean stop, not a failure.
            SuccessExitStatus = 143;
          };
          Install.WantedBy = [ "default.target" ];
        };

        # Claude Code remote control in a tmux session: `tmux attach -t claude-rc`.
        claude-rc = {
          Unit.Description = "Claude Code remote control (tmux session claude-rc)";
          Service = {
            Type = "forking";
            Environment = "PATH=${path}";
            WorkingDirectory = "${home}/claude-workspace";
            ExecStart = "${lib.getExe config.programs.tmux.package} new-session -d -s claude-rc ${pkgs.writeShellScript "claude-rc" ''
              while true; do
                claude remote-control --name "VPS" --permission-mode acceptEdits
                echo "Remote Control stopped, restarting in 15 s..."
                sleep 15
              done
            ''}";
            ExecStop = "${lib.getExe config.programs.tmux.package} kill-session -t claude-rc";
          };
          Install.WantedBy = [ "default.target" ];
        };
      };
    };
}
