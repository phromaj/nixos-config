# Home Manager supplies the defaults for each Claude Code launch.
# Compose settings and Rex's integration hooks at build time.
{
  flake.modules.homeManager.claude =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      claude = pkgs.agents.claude-code;
      claudeExe = lib.getExe claude;
      statusline = pkgs.writeShellApplication {
        name = "claude-statusline";
        runtimeInputs = [
          pkgs.jq
          pkgs.git
        ];
        bashOptions = [ ];
        text = "set -- claude\n" + builtins.readFile ../../scripts/agents/statusline.sh;
      };
      settingsPath = "${config.programs.claude-code.configDir}/settings.json";
    in
    {
      programs.claude-code = {
        enable = true;
        package = claude;
        settings = {
          attribution = {
            commit = "";
            pr = "";
            sessionUrl = false;
          };
          statusLine = {
            type = "command";
            command = lib.getExe statusline;
            padding = 0;
            refreshInterval = 30;
          };
          enabledPlugins."typescript-lsp@claude-plugins-official" = true;
          tui = "fullscreen";
          skipDangerousModePermissionPrompt = true;
          theme = "dark";
          switchModelsOnFlag = true;
          voice.enabled = true;
        };
      };

      agentSettings.files.claude = [ settingsPath ];

      home.file.${settingsPath}.source = lib.mkForce (
        config.agentSettings.mergeJson {
          name = "claude-settings.json";
          base = config.programs.claude-code.settings // {
            "$schema" = "https://json.schemastore.org/claude-code-settings.json";
          };
          overlays = config.agentSettings.overlays.claude or [ ];
        }
      );

      home.packages = [
        (config.agentSettings.wrapBin {
          name = "claude";
          exe = claudeExe;
        })
        # Claude without permission prompts.
        (config.agentSettings.wrapBin {
          name = "clodo";
          agent = "claude";
          exe = claudeExe;
          extraArgs = [ "--dangerously-skip-permissions" ];
        })
      ];
    };
}
