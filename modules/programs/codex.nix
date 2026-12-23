# Codex settings belong to Nix. Authentication and sessions stay app-owned;
# Rex's integration hooks are merged at build time, and
# session-settings trusts the immutable Nix-managed hooks automatically.
{
  flake.modules.homeManager.codex =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      home = config.home.homeDirectory;
      codexExe = lib.getExe config.programs.codex.package;
    in
    {
      programs.codex = {
        enable = true;
        package = pkgs.agents.codex;
        settings = {
          # Follow the default from the account catalog, falling back to the bundled catalog.
          model_reasoning_effort = "medium";
          plan_mode_reasoning_effort = "max";
          approvals_reviewer = "user";
          approval_policy = "never";
          sandbox_mode = "danger-full-access";
          features.hooks = true;
          projects.${home}.trust_level = "trusted";
        };
      };

      home.packages = [
        (config.agentSettings.wrapBin {
          name = "codex";
          exe = codexExe;
        })
      ];

      agentSettings.codexExe = codexExe;
      agentSettings.files.codex = [ ".codex/config.toml" ];

      home.file.".codex/hooks.json".source = config.agentSettings.mergeJson {
        name = "codex-hooks.json";
        overlays = config.agentSettings.overlays.codex or [ ];
      };
    };
}
