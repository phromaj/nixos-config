# Git hooks of this repository: the dev shell installs them, and direnv loads it
# on cd (.envrc, after one `direnv allow` per clone). They run the lint pinned
# by the flake (checks.nix); nothing here reaches a machine.
{ inputs, ... }:
{
  imports = [ inputs.git-hooks.flakeModule ];

  perSystem =
    { config, pkgs, ... }:
    let
      lint = "nix run --no-update-lock-file .#lint --";
    in
    {
      pre-commit = {
        # The hooks call nix, which the build sandbox lacks; checks.lint covers CI.
        check.enable = false;
        settings = {
          package = pkgs.prek;
          hooks = {
            architecture = {
              enable = true;
              name = "architecture rules";
              entry = "${lint} architecture";
              files = "\\.(nix|sh)$";
            };
            lint-nixfmt = {
              enable = true;
              name = "Nix formatting";
              entry = "${lint} nixfmt";
              files = "\\.nix$";
            };
            lint-statix = {
              enable = true;
              name = "Nix lint";
              entry = "${lint} statix";
              files = "\\.nix$";
            };
            lint-deadnix = {
              enable = true;
              name = "Unused Nix code";
              entry = "${lint} deadnix";
              files = "\\.nix$";
            };
            secrets = {
              enable = true;
              name = "staged secrets";
              entry = "${lint} secrets-staged";
              pass_filenames = false;
            };
            eval-hosts = {
              enable = true;
              name = "evaluate every host";
              entry = "${pkgs.lib.getExe pkgs.bash} scripts/ci/eval-hosts.sh";
              pass_filenames = false;
              always_run = true;
              stages = [ "pre-push" ];
            };
          };
        };
      };

      devShells.default = pkgs.mkShellNoCC { shellHook = config.pre-commit.installationScript; };
    };
}
