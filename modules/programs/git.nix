# Personal git identity.
{
  flake.modules.homeManager.git =
    { pkgs, ... }:
    {
      programs.git = {
        enable = true;
        package = if pkgs.stdenv.hostPlatform.isLinux then null else pkgs.git;
        settings = {
          user.name = "Alice Example";
          user.email = "alice@example.com";
          init.defaultBranch = "main";
        };
        ignores = [
          ".DS_Store"
          ".idea/"
          ".vscode/"
          "*.swp"
          "*~"
        ];
      };
    };
}
