# Repository checks.
# - lint: the architecture rules (ast-grep: sgconfig.yml, lint/rules/ and their
#   cases in lint/rule-tests/), nixfmt, statix (statix.toml), deadnix,
#   shellcheck (.shellcheckrc) and gitleaks.
{
  perSystem =
    { config, pkgs, ... }:
    let
      repo = ../..;
    in
    {
      packages.lint = pkgs.writeShellApplication {
        name = "lint";
        runtimeInputs = with pkgs; [
          ast-grep
          nixfmt
          statix
          deadnix
          shellcheck
          gitleaks
          findutils
          gitMinimal
        ];
        text = builtins.readFile ../../scripts/ci/lint.sh;
      };

      checks.lint =
        pkgs.runCommand "lint"
          {
            nativeBuildInputs = [ config.packages.lint ];
          }
          ''
            cd ${repo}
            lint all
            touch "$out"
          '';
    };
}
