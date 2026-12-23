# VS Code (Mac, from Homebrew): user settings.
{
  flake.modules.homeManager.vscode =
    { config, lib, ... }:
    {
      programs.vscode = {
        enable = true;
        package = null; # Homebrew cask (homebrew.nix)
        profiles.default.userSettings = {
          "explorer.fileNesting.patterns" = {
            "*.ts" = "\${capture}.js";
            "*.js" = "\${capture}.js.map, \${capture}.min.js, \${capture}.d.ts";
            "*.jsx" = "\${capture}.js";
            "*.tsx" = "\${capture}.ts";
            "tsconfig.json" = "tsconfig.*.json";
            "package.json" = "package-lock.json, yarn.lock, pnpm-lock.yaml, bun.lockb, bun.lock";
          }
          // lib.genAttrs [ "*.sqlite" "*.db" "*.sqlite3" "*.db3" "*.sdb" "*.s3db" ] (
            _: "\${capture}.\${extname}-*"
          );
          "github.copilot.nextEditSuggestions.enabled" = true;
          "projectManager.git.baseFolders" = [ "${config.home.homeDirectory}/Developer/" ];
          "terminal.external.osxExec" = "Rex.app";
          "terminal.integrated.initialHint" = false;
          "terminal.integrated.tabs.enabled" = false;
          "workbench.sideBar.location" = "right";
          "workbench.secondarySideBar.showLabels" = false;
          "editor.minimap.enabled" = false;
          "docker.extension.enableComposeLanguageServer" = false;
          "chat.viewSessions.enabled" = false;
          "github.copilot.chat.responsesApiReasoningEffort" = "high";
        };
      };
    };
}
