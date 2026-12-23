# Google Antigravity CLI, also as `antigravity`.
# Runs with `--dangerously-skip-permissions` and managed session `--settings`
# (including the custom statusLine) by default; `settings.json` stays local
# because `agy` rewrites it at startup (model, trustedWorkspaces, gcp).
{
  flake.modules.homeManager.antigravity =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      jsonFormat = pkgs.formats.json { };
      statusline = pkgs.writeShellApplication {
        name = "agy-statusline";
        runtimeInputs = [
          pkgs.jq
          pkgs.git
        ];
        bashOptions = [ ];
        text = "set -- agy\n" + builtins.readFile ../../scripts/agents/statusline.sh;
      };
      settingsFile = jsonFormat.generate "agy-settings.json" {
        allowNonWorkspaceAccess = true;
        statusLine = {
          type = "command";
          command = lib.getExe statusline;
          padding = 0;
        };
      };
    in
    {
      home.packages = [
        (config.agentSettings.wrapBin {
          name = "agy";
          exe = lib.getExe pkgs.agents.antigravity-cli;
          extraArgs = [
            "--dangerously-skip-permissions"
            "--settings"
            "${settingsFile}"
          ];
          aliases = [ "antigravity" ];
        })
      ];

      home.file.".gemini/config/hooks.json".source = config.agentSettings.mergeJson {
        name = "agy-hooks.json";
        mergeHooks = false;
        overlays = config.agentSettings.overlays.antigravity or [ ];
      };
    };
}
