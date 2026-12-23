# Copilot CLI keeps its settings in settings.json (config.json is its mutable
# state). Merge Home Manager settings with any host integration overlays.
{
  flake.modules.homeManager.copilot =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      settingsPath = "${config.programs.github-copilot-cli.configDir}/settings.json";
    in
    {
      programs.github-copilot-cli = {
        enable = true;
        package = pkgs.agents.copilot-cli;
        settings = {
          banner = "never";
          theme = "default";
          renderMarkdown = true;
        };
      };

      home.packages = [
        (config.agentSettings.wrapBin {
          name = "copilot";
          exe = lib.getExe' config.programs.github-copilot-cli.package "copilot";
        })
      ];

      agentSettings.files.copilot = [ settingsPath ];

      home.file = {
        ${settingsPath}.source = lib.mkForce (
          config.agentSettings.mergeJson {
            name = "copilot-settings.json";
            base = config.programs.github-copilot-cli.settings;
            overlays = config.agentSettings.overlays.copilot or [ ];
          }
        );
      };
    };
}
