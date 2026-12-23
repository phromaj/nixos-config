# pi: native settings; authentication, sessions and package state stay local.
{
  flake.modules.homeManager.pi =
    {
      pkgs,
      config,
      lib,
      ...
    }:
    {
      home.packages = [
        (config.agentSettings.wrapBin {
          name = "pi";
          exe = lib.getExe' config.programs.pi-coding-agent.package "pi";
        })
      ];

      programs.pi-coding-agent = {
        enable = true;
        package = pkgs.agents.pi;
        settings = {
          theme = "dark";
          defaultThinkingLevel = "high";
          packages = [
            "npm:pi-web-access"
            "npm:@ogulcancelik/pi-session-recall"
            "npm:@ogulcancelik/pi-auto-permissions"
            "npm:@narumitw/pi-btw"
            "npm:@narumitw/pi-codex-compact"
            "npm:pi-free"
          ];
          hideThinkingBlock = false;
        };
      };

      agentSettings.files.pi = [ "${config.home.homeDirectory}/.pi/agent/settings.json" ];
    };
}
